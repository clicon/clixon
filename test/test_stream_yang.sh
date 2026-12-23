#!/usr/bin/env bash
# Notifications without a YANG definition must not reach stream subscribers.
# Reuses the example notification YANG and injects events with a test RPC.

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

NCWAIT=10 # Wait (netconf valgrind may need more time)

cfg=$dir/conf.xml
fyang=$dir/example.yang
subout=$dir/sub.out
suberr=$dir/sub.err

cat <<EOF > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_FILE>$fyang</CLICON_YANG_MAIN_FILE>
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_DIR>/usr/local/lib/$APPNAME/backend</CLICON_BACKEND_DIR>
  <CLICON_BACKEND_REGEXP>example_backend.so$</CLICON_BACKEND_REGEXP>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>/usr/local/var/$APPNAME</CLICON_XMLDB_DIR>
  <CLICON_CLISPEC_DIR>/usr/local/lib/$APPNAME/clispec</CLICON_CLISPEC_DIR>
  <CLICON_CLI_DIR>/usr/local/lib/$APPNAME/cli</CLICON_CLI_DIR>
  <CLICON_CLI_MODE>$APPNAME</CLICON_CLI_MODE>
  <CLICON_STREAM_DISCOVERY_RFC5277>true</CLICON_STREAM_DISCOVERY_RFC5277>
  <CLICON_STREAM_PATH>streams</CLICON_STREAM_PATH>
</clixon-config>
EOF

# Same notification as example/main, plus a test RPC that injects events.
cat <<EOF > $fyang
module example {
    yang-version 1.1;
    namespace "urn:example:clixon";
    prefix ex;

    notification event {
        description "Example notification event.";
        leaf event-class {
            type string;
        }
        container reportingEntity {
            leaf card {
                type string;
            }
        }
        leaf severity {
            type string;
        }
    }
    rpc send-notification {
        description "Test RPC: send an event on the EXAMPLE stream.";
        input {
            anydata xml {
                description "Notification payload, for example <event>...</event>.";
            }
        }
    }
}
EOF

new "test params: -f $cfg"

if [ $BE -ne 0 ]; then
    new "kill old backend"
    sudo clixon_backend -zf $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg -- -n 3600"
    start_backend -s init -f $cfg -- -n 3600
fi

new "wait backend"
wait_backend

new "subscribe EXAMPLE stream"
(
    printf '%s' "$DEFAULTHELLO"
    chunked_framing "<rpc $DEFAULTNS><create-subscription xmlns=\"urn:ietf:params:xml:ns:netmod:notification\"><stream>EXAMPLE</stream></create-subscription></rpc>"
    sleep $NCWAIT
) | $clixon_netconf -qf $cfg > $subout 2> $suberr &
subpid=$!

new "wait subscription"
i=0
while [ $i -lt $NCWAIT ]; do
    if grep -q "<ok/>" $subout 2>/dev/null; then
        break
    fi
    sleep 1
    i=$((i+1))
done
if ! grep -q "<ok/>" $subout 2>/dev/null; then
    err "<ok/>" "$(cat $subout $suberr 2>/dev/null)"
fi

new "valid notification is delivered"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><send-notification xmlns=\"urn:example:clixon\"><xml><event xmlns=\"urn:example:clixon\"><event-class>fault</event-class><reportingEntity><card>Ethernet0</card></reportingEntity><severity>injected</severity></event></xml></send-notification></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "subscriber received valid notification"
i=0
while [ $i -lt $NCWAIT ]; do
    if grep -q "<severity>injected</severity>" $subout 2>/dev/null; then
        break
    fi
    sleep 1
    i=$((i+1))
done
if ! grep -q "<severity>injected</severity>" $subout 2>/dev/null; then
    err "<severity>injected</severity>" "$(cat $subout)"
fi

new "valid notification with unsorted children is delivered"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><send-notification xmlns=\"urn:example:clixon\"><xml><event xmlns=\"urn:example:clixon\"><severity>reordered</severity><reportingEntity><card>Ethernet0</card></reportingEntity><event-class>fault</event-class></event></xml></send-notification></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "subscriber received reordered notification"
i=0
while [ $i -lt $NCWAIT ]; do
    if grep -q "<severity>reordered</severity>" $subout 2>/dev/null; then
        break
    fi
    sleep 1
    i=$((i+1))
done
if ! grep -q "<severity>reordered</severity>" $subout 2>/dev/null; then
    err "<severity>reordered</severity>" "$(cat $subout)"
fi

new "unknown notification is rejected"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><send-notification xmlns=\"urn:example:clixon\"><xml><unknown xmlns=\"urn:example:unknown\"><severity>bad</severity></unknown></xml></send-notification></rpc>" "Invalid notification:" ""

new "unknown notification is not delivered"
sleep 1
if grep -q "<unknown" $subout 2>/dev/null; then
    err "no unknown notification" "$(cat $subout)"
fi

new "notification with unknown leaf is rejected"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><send-notification xmlns=\"urn:example:clixon\"><xml><event xmlns=\"urn:example:clixon\"><event-class>fault</event-class><extra>no</extra><severity>badleaf</severity></event></xml></send-notification></rpc>" "Invalid notification:" ""

new "notification with unknown leaf is not delivered"
sleep 1
if grep -q "<severity>badleaf</severity>" $subout 2>/dev/null; then
    err "no badleaf notification" "$(cat $subout)"
fi

kill $subpid 2>/dev/null
wait $subpid 2>/dev/null

if [ $BE -ne 0 ]; then
    new "Kill backend"
    pid=$(pgrep -u root -f clixon_backend)
    if [ -z "$pid" ]; then
        err "backend already dead"
    fi
    stop_backend -f $cfg
fi

rm -rf $dir

new "endtest"
