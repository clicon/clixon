#!/usr/bin/env bash
# Auto-cli edit modes (edit, up, top) inside an RFC 8528 YANG schema mount-point
# clixon-example is top-level, it mounts clixon-mount1 below top/mylist/root
# The example extends the main example using -- -m <name> -M <urn> for both backend and cli
# The example CLI plugin generates a clispec tree for the generic @mountpoint treeref
# Two mount-points x and y are used, with different data

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf_mount.xml
clispec=$dir/automode.cli
fyang=$dir/clixon-example.yang
fyang1=$dir/clixon-mount1.yang
fin=$dir/in

CFD=$dir/conf.d
test -d $CFD || mkdir -p $CFD

cat <<EOF > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_CONFIGDIR>$CFD</CLICON_CONFIGDIR>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_DIR>${dir}</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_FILE>$fyang</CLICON_YANG_MAIN_FILE>
  <CLICON_YANG_LIBRARY>true</CLICON_YANG_LIBRARY>
  <CLICON_CLISPEC_DIR>$dir</CLICON_CLISPEC_DIR>
  <CLICON_CLI_DIR>/usr/local/lib/$APPNAME/cli</CLICON_CLI_DIR>
  <CLICON_CLI_MODE>$APPNAME</CLICON_CLI_MODE>
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_DIR>/usr/local/lib/$APPNAME/backend</CLICON_BACKEND_DIR>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>$dir</CLICON_XMLDB_DIR>
  <CLICON_VALIDATE_STATE_XML>true</CLICON_VALIDATE_STATE_XML>
  <CLICON_YANG_SCHEMA_MOUNT>true</CLICON_YANG_SCHEMA_MOUNT>
</clixon-config>
EOF

cat <<EOF > $CFD/autocli.xml
<clixon-config xmlns="http://clicon.org/config">
  <autocli>
    <module-default>false</module-default>
    <list-keyword-default>kw-nokey</list-keyword-default>
    <grouping-treeref>true</grouping-treeref>
    <rule>
      <name>include clixon</name>
      <operation>enable</operation>
      <module-name>clixon-*</module-name>
    </rule>
  </autocli>
</clixon-config>
EOF

cat <<EOF > $fyang
module clixon-example{
  yang-version 1.1;
  namespace "urn:example:clixon";
  prefix ex;
  import ietf-yang-schema-mount {
    prefix yangmnt;
  }
  container top{
    list mylist{
      key name;
      leaf name{
        type string;
      }
      container root{
         presence "Otherwise root is not visible";
         yangmnt:mount-point "mylabel"{
            description "Root for other yang models";
         }
      }
    }
  }
}
EOF

cat <<EOF > $fyang1
module clixon-mount1{
  yang-version 1.1;
  namespace "urn:example:mount1";
  prefix m1;
  container mount1{
    list mylist1{
      key name1;
      leaf name1{
        type string;
      }
      leaf value1{
        type string;
      }
    }
  }
}
EOF

cat <<EOF > $clispec
CLICON_MODE="example";
CLICON_PROMPT="%U@%H %W> ";
CLICON_PLUGIN="example_cli";

edit @datamodelmode, cli_auto_edit("basemodel");
up, cli_auto_up("basemodel");
top, cli_auto_top("basemodel");
set @datamodel, cli_auto_set();
show("Show a particular state of the system"){
    configuration("Show configuration"), cli_show_auto_mode("candidate", "xml", true, false);
}
EOF

new "test params: -f $cfg"

if [ $BE -ne 0 ]; then
    new "kill old backend"
    sudo clixon_backend -zf $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg -- -m clixon-mount1 -M urn:example:mount1"
    start_backend -s init -f $cfg -- -m clixon-mount1 -M urn:example:mount1
fi

new "wait backend"
wait_backend

new "Add mount-points x and y with data"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><top xmlns=\"urn:example:clixon\"><mylist><name>x</name><root><mount1 xmlns=\"urn:example:mount1\"><mylist1><name1>x1</name1><value1>vx1</value1></mylist1></mount1></root></mylist><mylist><name>y</name><root><mount1 xmlns=\"urn:example:mount1\"><mylist1><name1>y1</name1><value1>vy1</value1></mylist1></mount1></root></mylist></top></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "netconf commit"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><commit/></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

CLI="$clixon_cli -f $cfg -- -m clixon-mount1 -M urn:example:mount1"

cat <<EOF > $fin
edit top mylist x root mount1 mylist1 x1
show configuration
EOF
new "edit mode inside mount-point; show"
expectpart "$(cat $fin | $CLI 2>&1)" 0 "<name1>x1</name1>" "<value1>vx1</value1>" --not-- "vy1" "unknown-element"

cat <<EOF > $fin
edit top mylist x root mount1 mylist1 x1
up
show configuration
EOF
new "up inside mount-point keeps the mount-point prefix; show"
expectpart "$(cat $fin | $CLI 2>&1)" 0 "<name1>x1</name1>" --not-- "vy1" "unknown-element"

# Entering an edit mode inside a mount-point twice in a session used to abort with double free
cat <<EOF > $fin
edit top mylist x root mount1
top
edit top mylist x root mount1
show configuration
EOF
new "edit inside mount-point, top, edit again; show"
expectpart "$(cat $fin | $CLI 2>&1)" 0 "<name1>x1</name1>" --not-- "vy1" "double free" "corruption"

# up from the top of the mounted yang-spec moves to the mount-point, and then to its parent
cat <<EOF > $fin
edit top mylist x root mount1
up
show configuration
EOF
new "up from the top of a mounted yang-spec; show is at the mount-point"
expectpart "$(cat $fin | $CLI 2>&1)" 0 '<mount1 xmlns="urn:example:mount1">' "<name1>x1</name1>" --not-- '<top xmlns="urn:example:clixon">' "vy1"

cat <<EOF > $fin
edit top mylist x root mount1
up
up
show configuration
EOF
new "up twice from the top of a mounted yang-spec; show is at the list entry"
expectpart "$(cat $fin | $CLI 2>&1)" 0 "<name>x</name>" "<root>" --not-- '<top xmlns="urn:example:clixon">' "vy1"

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
