#!/usr/bin/env bash
# CLI insert/move of ordered-by user list and leaf-list entries
# Covers before/after/first/last, create-on-insert, nested lists, composite keys
# and negative cases: ordered-by system, missing neighbour

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf_yang.xml
fyang=$dir/$APPNAME.yang
clidir=$dir/cli
if [ -d $clidir ]; then
    rm -rf $clidir/*
else
    mkdir $clidir
fi

AUTOCLI=$(autocli_config ${APPNAME} kw-nokey false)

cat <<EOF > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_DIR>$dir</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_FILE>$fyang</CLICON_YANG_MAIN_FILE>
  <CLICON_CLISPEC_DIR>$clidir</CLICON_CLISPEC_DIR>
  <CLICON_CLI_DIR>/usr/local/lib/$APPNAME/cli</CLICON_CLI_DIR>
  <CLICON_CLI_MODE>$APPNAME</CLICON_CLI_MODE>
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>/usr/local/var/$APPNAME</CLICON_XMLDB_DIR>
  ${AUTOCLI}
</clixon-config>
EOF

cat <<EOF > $fyang
module $APPNAME {
  namespace "urn:example:insert";
  prefix ex;
  leaf-list ul {
    ordered-by user;
    type string;
  }
  leaf-list sl {
    ordered-by system;
    type string;
  }
  list ur {
    ordered-by user;
    key k;
    leaf k { type string; }
    leaf v { type string; }
  }
  list sr {
    ordered-by system;
    key k;
    leaf k { type string; }
  }
  list ck {
    ordered-by user;
    key "a b";
    leaf a { type string; }
    leaf b { type string; }
  }
  container acl {
    list rule {
      ordered-by user;
      key name;
      leaf name { type string; }
    }
  }
}
EOF

cat <<EOF > $clidir/ex.cli
CLICON_MODE="example";
CLICON_PROMPT="%U@%H> ";
CLICON_PLUGIN="example_cli";

set @datamodel, cli_auto_set();
merge @datamodel, cli_auto_merge();
insert @datamodelinsert, cli_auto_insert();
show config, cli_show_config("candidate", "xml", "/", NULL, false);
commit, cli_commit();
EOF

new "test params: -f $cfg"
if [ $BE -ne 0 ]; then
    new "kill old backend"
    sudo clixon_backend -z -f $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg"
    start_backend -s init -f $cfg
fi

new "wait backend"
wait_backend

new "set leaf-list and lists"
expectpart "$($clixon_cli -1 -f $cfg merge ul a)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg merge ul b)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg merge ul c)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg set ur a)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg set ur b)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg set ur c)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg set ck x 1)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg set ck y 2)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg set acl rule allow)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg set acl rule deny)" 0 "^$"

new "leaf-list insert c before a"
expectpart "$($clixon_cli -1 -f $cfg insert ul c before a)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ul xmlns="urn:example:insert">c</ul><ul xmlns="urn:example:insert">a</ul><ul xmlns="urn:example:insert">b</ul>'

new "leaf-list insert new d after a"
expectpart "$($clixon_cli -1 -f $cfg insert ul d after a)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ul xmlns="urn:example:insert">c</ul><ul xmlns="urn:example:insert">a</ul><ul xmlns="urn:example:insert">d</ul><ul xmlns="urn:example:insert">b</ul>'

new "leaf-list insert b first"
expectpart "$($clixon_cli -1 -f $cfg insert ul b first)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ul xmlns="urn:example:insert">b</ul><ul xmlns="urn:example:insert">c</ul><ul xmlns="urn:example:insert">a</ul><ul xmlns="urn:example:insert">d</ul>'

new "leaf-list insert b last"
expectpart "$($clixon_cli -1 -f $cfg insert ul b last)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ul xmlns="urn:example:insert">c</ul><ul xmlns="urn:example:insert">a</ul><ul xmlns="urn:example:insert">d</ul><ul xmlns="urn:example:insert">b</ul>'

new "list insert c before a"
expectpart "$($clixon_cli -1 -f $cfg insert ur c before a)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ur xmlns="urn:example:insert"><k>c</k></ur><ur xmlns="urn:example:insert"><k>a</k></ur><ur xmlns="urn:example:insert"><k>b</k></ur>'

new "list insert new d after a"
expectpart "$($clixon_cli -1 -f $cfg insert ur d after a)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ur xmlns="urn:example:insert"><k>c</k></ur><ur xmlns="urn:example:insert"><k>a</k></ur><ur xmlns="urn:example:insert"><k>d</k></ur><ur xmlns="urn:example:insert"><k>b</k></ur>'

new "list insert b first"
expectpart "$($clixon_cli -1 -f $cfg insert ur b first)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ur xmlns="urn:example:insert"><k>b</k></ur><ur xmlns="urn:example:insert"><k>c</k></ur><ur xmlns="urn:example:insert"><k>a</k></ur><ur xmlns="urn:example:insert"><k>d</k></ur>'

new "composite key insert y 2 before x 1"
expectpart "$($clixon_cli -1 -f $cfg insert ck y 2 before x 1)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 '<ck xmlns="urn:example:insert"><a>y</a><b>2</b></ck><ck xmlns="urn:example:insert"><a>x</a><b>1</b></ck>'

new "nested list insert deny before allow"
expectpart "$($clixon_cli -1 -f $cfg insert acl rule deny before allow)" 0 "^$"
expectpart "$($clixon_cli -1 -f $cfg show config)" 0 "<rule><name>deny</name></rule><rule><name>allow</name></rule>"

new "negative: ordered-by system leaf-list"
expectpart "$($clixon_cli -1 -f $cfg -l o insert sl a before b)" 255 "CLI syntax error"

new "negative: ordered-by system list"
expectpart "$($clixon_cli -1 -f $cfg -l o insert sr a before b)" 255 "CLI syntax error"

new "negative: missing neighbour"
expectpart "$($clixon_cli -1 -f $cfg -l o insert ur a before missing)" 255 "missing-instance"

if [ $BE -ne 0 ]; then
    new "Kill backend"
    pid=$(pgrep -u root -f clixon_backend)
    if [ -z "$pid" ]; then
        err "backend already dead"
    fi
    stop_backend -f $cfg
fi

rm -rf $dir
