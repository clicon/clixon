#!/usr/bin/env bash
# Transaction progress notifications
# example_backend emits transaction-progress from main_complete().
# A second netconf client subscribes to the TRANSACTION stream and the test
# checks the notification XML. clixon_cli commit must print the same message
# and return, not block after the rpc-reply.
#
# 1. Subscribe, commit via netconf, check the notification XML
# 2. Commit via the CLI, check the terminal line and a second notification
# 3. Restart the backend and commit again, so the second check is not the first message

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf_yang.xml
fyang=$dir/trans.yang
flog=$dir/backend.log
subout=$dir/sub.out
touch $flog
: > "$subout"

cat <<EOF > $fyang
module trans{
   yang-version 1.1;
   namespace "urn:example:clixon";
   prefix ex;
   container x {
    list y {
      key "a";
      leaf a {
        type int32;
      }
    }
  }
}
EOF

cat <<EOF > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_FILE>$fyang</CLICON_YANG_MAIN_FILE>
  <CLICON_CLISPEC_DIR>/usr/local/lib/$APPNAME/clispec</CLICON_CLISPEC_DIR>
  <CLICON_BACKEND_DIR>/usr/local/lib/$APPNAME/backend</CLICON_BACKEND_DIR>
  <CLICON_NETCONF_DIR>/usr/local/lib/$APPNAME/netconf</CLICON_NETCONF_DIR>
  <CLICON_RESTCONF_DIR>/usr/local/lib/$APPNAME/restconf</CLICON_RESTCONF_DIR>
  <CLICON_CLI_DIR>/usr/local/lib/$APPNAME/cli</CLICON_CLI_DIR>
  <CLICON_CLI_MODE>$APPNAME</CLICON_CLI_MODE>
  <CLICON_STREAM_DISCOVERY_RFC5277>true</CLICON_STREAM_DISCOVERY_RFC5277>
  <CLICON_SOCK>$dir/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>$dir</CLICON_XMLDB_DIR>
</clixon-config>
EOF

subpid=""

# Drop the subscriber. Safe to call when it was never started.
function stop_sub(){
    if [ -n "$subpid" ]; then
        kill "$subpid" 2>/dev/null || true
        wait "$subpid" 2>/dev/null || true
        subpid=""
    fi
    # Close the fifo writer so a stuck reader sees EOF.
    exec 3>&- 2>/dev/null || true
}

trap stop_sub EXIT

# Subscribe to TRANSACTION and keep the session open. Notifications land in $subout.
# A coproc loses its fds when this function returns, so the session is a fifo
# whose write end stays open on fd 3 for the rest of the test.
function start_sub(){
    local rpc

    stop_sub
    : > "$subout"
    rm -f "$dir/sub.in"
    mkfifo "$dir/sub.in"
    rpc=$(chunked_framing "<rpc $DEFAULTNS><create-subscription xmlns=\"urn:ietf:params:xml:ns:netmod:notification\"><stream>TRANSACTION</stream></create-subscription></rpc>")
    $clixon_netconf -qf $cfg < "$dir/sub.in" > "$subout" 2>&1 &
    subpid=$!
    exec 3<>"$dir/sub.in"
    # $(chunked_framing) drops the trailing newline. The chunk parser stays
    # in the end-of-frame state until that newline arrives, and -q writes
    # nothing until the rpc is complete.
    printf '%s%s\n' "$DEFAULTHELLO" "$rpc" >&3
}

# Wait until pat is present in the subscriber output.
function wait_sub(){
    local pat="$1"
    local i=0

    while [ $i -lt 50 ]; do
        if grep -q "$pat" "$subout"; then
            return 0
        fi
        sleep 0.1
        i=$((i+1))
    done
    echo "--- subscriber output ---"
    cat "$subout"
    echo "--- end ---"
    err "$pat" "$(cat "$subout")"
}

# The notification body, not the backend log.
function check_xml(){
    local n="$1"

    wait_sub "example_backend: transaction complete"
    if ! grep -q "<transaction-progress" "$subout"; then
        err "<transaction-progress" "$(cat "$subout")"
    fi
    if ! grep -q "http://clicon.org/lib" "$subout"; then
        err "http://clicon.org/lib" "$(cat "$subout")"
    fi
    if ! grep -Eq "<session-id>[1-9][0-9]*</session-id>" "$subout"; then
        err "nonzero session-id" "$(cat "$subout")"
    fi
    if ! grep -Eq "<transaction-id>[0-9]+</transaction-id>" "$subout"; then
        err "transaction-id" "$(cat "$subout")"
    fi
    if ! grep -q "<severity>info</severity>" "$subout"; then
        err "<severity>info</severity>" "$(cat "$subout")"
    fi
    if ! grep -q "<message>example_backend: transaction complete</message>" "$subout"; then
        err "<message>example_backend: transaction complete</message>" "$(cat "$subout")"
    fi
    if [ "$(grep -c "example_backend: transaction complete" "$subout")" -ne "$n" ]; then
        err "$n notifications" "$(cat "$subout")"
    fi
}

new "test params: -f $cfg"

if [ $BE -ne 0 ]; then
    new "kill old backend"
    sudo clixon_backend -zf $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg -l f$flog"
    start_backend -s init -f $cfg -l f$flog
fi

new "wait backend"
wait_backend

new "subscribe to TRANSACTION"
start_sub
wait_sub "<ok/>"

new "1. edit candidate"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><x xmlns='urn:example:clixon'><y><a>0</a></y></x></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "1. netconf commit"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><commit/></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "1. check notification XML"
check_xml 1

new "2. edit candidate again"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><x xmlns='urn:example:clixon'><y><a>1</a></y></x></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "2. cli commit prints progress and returns"
expectpart "$(timeout 20 $clixon_cli -1 -f $cfg commit 2>&1)" 0 "Info: example_backend: transaction complete"

new "2. subscriber received the second notification"
check_xml 2

new "3. restart backend"
stop_sub
if [ $BE -ne 0 ]; then
    sudo clixon_backend -z -f $cfg
    if [ $? -ne 0 ]; then
        err "kill backend"
    fi
    start_backend -s init -f $cfg -l f$flog
fi
new "3. wait backend"
wait_backend

new "3. subscribe again"
start_sub
wait_sub "<ok/>"

new "3. edit candidate"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><x xmlns='urn:example:clixon'><y><a>2</a></y></x></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "3. netconf commit"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><commit/></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "3. check a fresh notification"
check_xml 1

stop_sub
trap - EXIT

if [ $BE -ne 0 ]; then
    new "Kill backend"
    sudo clixon_backend -z -f $cfg
    if [ $? -ne 0 ]; then
        err "kill backend"
    fi
fi

rm -rf "$dir"

new "endtest"
endtest
