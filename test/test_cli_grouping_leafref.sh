#!/usr/bin/env bash
# Leafrefs inside a grouping that is used from another module (OpenConfig style).
# Unprefixed path steps in the grouping must resolve in the namespace of the
# using module (RFC 7950 Sec 6.4.1), not in the module defining the grouping.
# Two using modules: example imports the defining module with another prefix
# (a wrong-module path fails loudly: unbound prefix), example-same imports it
# with its own prefix (a wrong-module path silently matches nothing).

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

cfg=$dir/conf_yang.xml

cat <<EOF1 > $dir/example-defs.yang
module example-defs {
    yang-version 1.1;
    namespace "urn:example:defs";
    prefix defs;
    typedef intf-ref {
        type leafref { path "../interface/name"; }
    }
    grouping interfaces-top {
        list interface {
            key name;
            leaf name {
                type leafref { path "../config/name"; }
            }
            container config {
                leaf name { type string; }
                leaf mtu { type uint16; }
            }
        }
        leaf primary {
            type leafref { path "../interface/name"; }
        }
        leaf any {
            type union {
                type leafref { path "../interface/name"; }
                type enumeration { enum none; }
            }
        }
        leaf secondary {
            type defs:intf-ref;
        }
    }
}
EOF1

cat <<EOF1 > $dir/example.yang
module example {
    yang-version 1.1;
    namespace "urn:example:clixon";
    prefix ex;
    // The defining module's prefix defs is deliberately unavailable here.
    import example-defs { prefix d; }
    container top {
        uses d:interfaces-top;
    }
}
EOF1

cat <<EOF1 > $dir/example-same.yang
module example-same {
    yang-version 1.1;
    namespace "urn:example:same";
    prefix same;
    // Imports with the defining module's own prefix: a path built in the
    // wrong module resolves to urn:example:defs and silently matches nothing.
    import example-defs { prefix defs; }
    container top2 {
        uses defs:interfaces-top;
    }
}
EOF1

AUTOCLI=$(autocli_config 'example*' kw-nokey false | sed 's|<autocli>|<autocli><completion-default>true</completion-default>|')
cat <<EOF1 > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_DIR>$dir</CLICON_YANG_MAIN_DIR>
  <CLICON_CLI_MODE>example</CLICON_CLI_MODE>
  <CLICON_CLISPEC_DIR>$dir</CLICON_CLISPEC_DIR>
  <CLICON_SOCK>$dir/backend.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>$dir/backend.pid</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>$dir</CLICON_XMLDB_DIR>
  <CLICON_XMLDB_PRETTY>false</CLICON_XMLDB_PRETTY>
  ${AUTOCLI}
</clixon-config>
EOF1

cat <<EOF1 > $dir/example.cli
CLICON_MODE="example";
set @datamodel, cli_auto_set();
validate, cli_validate();
show, cli_show_auto_mode("candidate", "xml", true, false);
quit, cli_quit();
EOF1

new "test params: -s init -f $cfg"
if [ $BE -ne 0 ]; then
    new "start backend"
    start_backend -s init -f $cfg
fi

new "wait backend"
wait_backend

# Silent case first: same import prefix as the defining module
new "populate top2 interface eth0"
expectpart "$($clixon_cli -1 -f $cfg set top2 interface eth0 config name eth0 2>&1)" 0 '^$'
exit
new "populate top2 interface eth1"
expectpart "$($clixon_cli -1 -f $cfg set top2 interface eth1 config name eth1 2>&1)" 0 '^$'

new "same-prefix import: completion of key leafref ../config/name"
expectpart "$(printf 'set top2 interface ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' --not-- 'Netconf error' 'Syntax error' 'No such type'

new "same-prefix import: completion of unprefixed relative leafref"
expectpart "$(printf 'set top2 primary ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' --not-- 'Netconf error' 'Syntax error' 'No such type'

new "same-prefix import: completion of union leafref"
expectpart "$(printf 'set top2 any ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' 'none' --not-- 'Netconf error' 'Syntax error' 'No such type'

new "same-prefix import: completion of prefixed typedef leafref"
expectpart "$(printf 'set top2 secondary ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' --not-- 'Netconf error' 'Syntax error' 'No such type'

# Loud case: different import prefix
new "populate interface eth0"
expectpart "$($clixon_cli -1 -f $cfg set top interface eth0 config name eth0 2>&1)" 0 '^$'

new "populate interface eth1"
expectpart "$($clixon_cli -1 -f $cfg set top interface eth1 config name eth1 2>&1)" 0 '^$'

new "completion of OpenConfig-style key leafref ../config/name in grouping"
expectpart "$(printf 'set top interface ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' --not-- 'Netconf error' 'Syntax error' 'No such type'

new "completion of unprefixed relative leafref in cross-module grouping"
expectpart "$(printf 'set top primary ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' --not-- 'Netconf error' 'Syntax error' 'No such type'

new "completion of union leafref in cross-module grouping"
expectpart "$(printf 'set top any ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' 'none' --not-- 'Netconf error' 'Syntax error' 'No such type'

new "completion of prefixed typedef leafref in cross-module grouping"
expectpart "$(printf 'set top secondary ?\025quit\n' | $clixon_cli -f $cfg 2>&1)" 0 'eth0' 'eth1' --not-- 'Netconf error' 'Syntax error' 'No such type'

new "set grouping leafrefs to existing targets eth0"
expectpart "$($clixon_cli -1 -f $cfg set top primary eth0 2>&1)" 0 '^$'

new "set grouping leafrefs to existing targets eth1"
expectpart "$($clixon_cli -1 -f $cfg set top any eth1 2>&1)" 0 '^$'

new "set grouping leafrefs to existing targets secondary eth1"
expectpart "$($clixon_cli -1 -f $cfg set top secondary eth1 2>&1)" 0 '^$'

new "grouping leafrefs validate against existing targets"
expectpart "$($clixon_cli -1 -f $cfg validate 2>&1)" 0 '^$'

new "set grouping leafref without a target"
expectpart "$($clixon_cli -1 -f $cfg set top primary nosuch 2>&1)" 0 '^$'

new "reject grouping leafref without a target"
expectpart "$($clixon_cli -1 -f $cfg validate 2>&1)" 255 'instance-required'

if [ $BE -ne 0 ]; then
    new "kill backend"
    stop_backend -f $cfg
fi
rm -rf $dir
new "endtest"
endtest
