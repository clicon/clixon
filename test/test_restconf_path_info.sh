#!/usr/bin/env bash
# RESTCONF rpc config-path-info and translate-format error replies
# Errors of these RPCs must be sent as <rpc-reply><rpc-error>, otherwise restconf cannot
# interpret them and replies with "restconf RPC does not have single input"
# See also test_path_info.sh for the same RPCs using NETCONF

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf.xml
fyang=$dir/extra.yang
fyang1=$dir/example.yang

# Define default restconfig config: RESTCONFIG
RESTCONFIG=$(restconf_config none false)
if [ $? -ne 0 ]; then
    err1 "Error when generating certs"
fi

cat <<EOF > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_FEATURE>clixon-restconf:allow-auth-none</CLICON_FEATURE> <!-- Use auth-type=none -->
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_DIR>$dir</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_FILE>$fyang</CLICON_YANG_MAIN_FILE>
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>$dir/restconf.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>/usr/local/var/$APPNAME</CLICON_XMLDB_DIR>
  <CLICON_YANG_LIBRARY>false</CLICON_YANG_LIBRARY>
  $RESTCONFIG
</clixon-config>
EOF

cat <<EOF > $fyang1
module example{
   yang-version 1.1;
   prefix ex;
   namespace "urn:example:clixon";
   container table{
      list parameter{
         key name;
         leaf name{
            type string;
         }
         leaf value{
            type string;
         }
      }
   }
}
EOF

cat <<EOF > $fyang
module extra{
   yang-version 1.1;
   prefix x;
   namespace "urn:example:extra";
   import example{
     prefix ex;
   }
   augment "/ex:table/ex:parameter" {
      leaf extra {
         type string;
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
    sudo pkill -f clixon_backend # to be sure

    new "start backend -s init -f $cfg"
    start_backend -s init -f $cfg
fi

new "wait backend"
wait_backend

if [ $RC -ne 0 ]; then
    new "kill old restconf daemon"
    stop_restconf_pre

    new "start restconf daemon"
    start_restconf -f $cfg
fi

new "wait restconf"
wait_restconf

new "restconf POST config-path-info api-path"
expectpart "$(curl $CURLOPTS -X POST -H "Content-Type: application/yang-data+json" -d '{"clixon-lib:input":{"api-path":"/example:table/parameter=a/extra:extra"}}' $RCPROTO://localhost/restconf/operations/clixon-lib:config-path-info)" 0 "HTTP/$HVER 200" '"clixon-lib:output":{' '"module":"extra"'

new "restconf POST config-path-info api-path unknown element, expect error"
expectpart "$(curl $CURLOPTS -X POST -H "Content-Type: application/yang-data+json" -d '{"clixon-lib:input":{"api-path":"/example:table/nonexistent"}}' $RCPROTO://localhost/restconf/operations/clixon-lib:config-path-info)" 0 "HTTP/$HVER 400" '"error-tag":"unknown-element"' '"bad-element":"nonexistent"' --not-- "does not have single input"

new "restconf POST config-path-info xpath unknown prefix, expect error"
expectpart "$(curl $CURLOPTS -X POST -H "Content-Type: application/yang-data+json" -d '{"clixon-lib:input":{"xpath":"/ccl:table"}}' $RCPROTO://localhost/restconf/operations/clixon-lib:config-path-info)" 0 "HTTP/$HVER 400" '"error-tag":"invalid-value"' '"error-message":"No namespace found for prefix: ccl"' --not-- "does not have single input"

new "restconf POST config-path-info xpath invalid syntax, expect error"
expectpart "$(curl $CURLOPTS -X POST -H "Content-Type: application/yang-data+json" -d '{"clixon-lib:input":{"xpath":"/ex:table/ex:parameter[ex:name='"'"'a"}}' $RCPROTO://localhost/restconf/operations/clixon-lib:config-path-info)" 0 "HTTP/$HVER 412" '"error-tag":"operation-failed"' 'xpath parser' --not-- "does not have single input"

new "restconf POST translate-format unknown element, expect error"
expectpart "$(curl $CURLOPTS -X POST -H "Content-Type: application/yang-data+xml" -d '<input xmlns="http://clicon.org/lib"><format>text</format><xml><table xmlns="urn:example:clixon"><nonexistent/></table></xml></input>' $RCPROTO://localhost/restconf/operations/clixon-lib:translate-format)" 0 "HTTP/$HVER 400" '"error-tag":"unknown-element"' '"bad-element":"nonexistent"' --not-- "does not have single input"

if [ $RC -ne 0 ]; then
    new "Kill restconf daemon"
    stop_restconf
fi

if [ $BE -ne 0 ]; then
    new "Kill backend"
    # Check if premature kill
    pid=$(pgrep -u root -f clixon_backend)
    if [ -z "$pid" ]; then
        err "backend already dead"
    fi
    # kill backend
    stop_backend -f $cfg
fi

rm -rf $dir

new "endtest"
endtest
