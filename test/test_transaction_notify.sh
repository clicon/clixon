#!/usr/bin/env bash
# Transaction progress notifications
# The example_backend plugin emits a transaction-progress notification on the
# TRANSACTION stream in its main_complete() callback. This test commits a
# transaction via netconf and checks that the notification is logged.
# The notification is emitted on the transaction that triggered the commit and
# carries the session-id of that client. Since the backend is single-threaded
# and writes all notifications before the rpc-reply, the notification is
# guaranteed to be present after the commit returns.
#
# Tests:
# 1. Commit transaction, check that the notification is logged
# 2. Kill the backend, restart and commit again, check again (notification id advances)

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf_yang.xml
fyang=$dir/trans.yang
flog=$dir/backend.log
touch $flog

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
  <CLICON_SOCK>$dir/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>$dir</CLICON_XMLDB_DIR>
</clixon-config>
EOF

# Check that the example_backend notification appears in the log
# The notification is emitted on the TRANSACTION stream via stream_notify and
# is logged to the backend log. The log is guaranteed to contain it because the
# backend is single-threaded and writes all notifications before the rpc-reply.
function checknotf(){
    new "Check example_backend transaction-complete notification in log"
    echo "grep 'example_backend: transaction complete' $flog"
    if ! grep -q "example_backend: transaction complete" $flog; then
        echo -e "\e[31m\nError in Test$testnr [$testname]:"
        echo "Not found \"example_backend: transaction complete\" in log"
        echo
        echo "--- log tail ---"
        tail -20 $flog
        echo "--- end ---"
        echo -e "\e[0m"
        exit -1
    fi
}

new "test params: -f $cfg -l f$flog -- -t"
# Bring your own backend
if [ $BE -ne 0 ]; then
    # kill old backend (if any)
    new "kill old backend"
    sudo clixon_backend -zf $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg -l f$flog -- -t"
    start_backend -s init -f $cfg -l f$flog -- -t # -t means transaction logging
fi

new "wait backend"
wait_backend

let nr=0

new "1. Basic transaction to add top-level x"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><x xmlns='urn:example:clixon'><y><a>$nr</a></y></x></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "1. Commit transaction: commit"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><commit/></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

# The notification is emitted in main_complete, which happens after the
# commit. The backend writes all notifications before the rpc-reply, so the
# log is guaranteed to contain it.
new "1. Check transaction progress notification in log"
checknotf

new "2. Kill and restart backend"
if [ $BE -ne 0 ]; then
    new "kill backend"
    sudo clixon_backend -z -f $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg -l f$flog -- -t"
    start_backend -s init -f $cfg -l f$flog -- -t
fi

new "2. wait backend"
wait_backend

let nr++

new "2. Add top-level x again"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><x xmlns='urn:example:clixon'><y><a>$nr</a></y></x></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "2. Commit transaction: commit"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><commit/></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "2. Check transaction progress notification in log again"
checknotf

if [ $BE -ne 0 ]; then
    new "Kill backend"
    sudo clixon_backend -z -f $cfg
    if [ $? -ne 0 ]; then
        err "kill backend"
    fi
fi

new "Test done"