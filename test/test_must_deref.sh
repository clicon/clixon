#!/usr/bin/env bash
# Test YANG must with deref() of a leafref, combined with a local condition
#   leaf policy (leafref to policy name) with must:
#     "not(starts-with(../if-name, 'tunnel')) or "
#     "not(deref(.)/../rules/rule[direction = 'out'])"
# deref() jumps to the leafref target, which may be anywhere in the tree.
# Therefore the must needs to be re-evaluated also when only the
# referenced policy changes, and the interface entry itself is unchanged.
# The test does not depend on debug logs so it can be run on older releases.

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf.xml
fyang=$dir/test.yang

cat <<EOF > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_DIR>$dir</CLICON_YANG_MAIN_DIR>
  <CLICON_CLISPEC_DIR>/usr/local/lib/$APPNAME/clispec</CLICON_CLISPEC_DIR>
  <CLICON_CLI_DIR>/usr/local/lib/$APPNAME/cli</CLICON_CLI_DIR>
  <CLICON_CLI_MODE>$APPNAME</CLICON_CLI_MODE>
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>$dir/backend.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>$dir</CLICON_XMLDB_DIR>
</clixon-config>
EOF

cat <<EOF > $fyang
module test {
   yang-version 1.1;
   namespace "urn:example:test";
   prefix t;
   revision 2026-12-16;

   container system {
      container policies {
         list policy {
            key name;
            leaf name {
               type string;
            }
            container rules {
               list rule {
                  key sequence;
                  leaf sequence {
                     type uint32;
                  }
                  leaf direction {
                     type string;
                  }
               }
            }
         }
      }
      container interfaces {
         list interface {
            key if-name;
            leaf if-name {
               type string;
            }
            leaf policy {
               type leafref {
                  path "/t:system/t:policies/t:policy/t:name";
               }
               must "not(starts-with(../if-name, 'tunnel')) or "
                  + "not(deref(.)/../rules/rule[direction = 'out'])" {
                  error-message "A policy with an OUT rule cannot be applied to a tunnel interface.";
               }
            }
         }
      }
   }
}
EOF

ERRMSG="A policy with an OUT rule cannot be applied to a tunnel interface"

# Edit candidate (merge)
# Args: 1: config xml
function edit()
{
    expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" \
"<rpc $DEFAULTNS><edit-config><target><candidate/></target><config>$1</config></edit-config></rpc>" \
"<rpc-reply $DEFAULTNS><ok/></rpc-reply>"
}

# Validate candidate and commit, both expected to succeed
function ok_commit()
{
    new "validate ok"
    expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" \
"<rpc $DEFAULTNS><validate><source><candidate/></source></validate></rpc>" \
"<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

    new "commit ok"
    expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" \
"<rpc $DEFAULTNS><commit/></rpc>" \
"<rpc-reply $DEFAULTNS><ok/></rpc-reply>"
}

# Validate candidate and commit, both expected to fail with must error, then discard
function fail_commit()
{
    new "validate expect must error"
    expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" \
"<rpc $DEFAULTNS><validate><source><candidate/></source></validate></rpc>" \
"<rpc-error>.*$ERRMSG"

    new "commit expect must error"
    expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" \
"<rpc $DEFAULTNS><commit/></rpc>" \
"<rpc-error>.*$ERRMSG"

    new "discard"
    expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" \
"<rpc $DEFAULTNS><discard-changes/></rpc>" \
"<rpc-reply $DEFAULTNS><ok/></rpc-reply>"
}

new "test params: -f $cfg"

if [ $BE -ne 0 ]; then
    new "kill old backend"
    sudo clixon_backend -zf $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg"
    start_backend -s init -f $cfg
fi

new "wait backend"
wait_backend

# 1. All in one edit, out rule on tunnel interface
new "1. add policy foo with out rule and tunnel0 referring to it"
edit "<system xmlns=\"urn:example:test\"><policies><policy><name>foo</name><rules><rule><sequence>1</sequence><direction>out</direction></rule></rules></policy></policies><interfaces><interface><if-name>tunnel0</if-name><policy>foo</policy></interface></interfaces></system>"
fail_commit

# 2. Valid: policy with only in rule on tunnel interface
new "2. add policy foo with in rule and tunnel0 referring to it"
edit "<system xmlns=\"urn:example:test\"><policies><policy><name>foo</name><rules><rule><sequence>1</sequence><direction>in</direction></rule></rules></policy></policies><interfaces><interface><if-name>tunnel0</if-name><policy>foo</policy></interface></interfaces></system>"
ok_commit

# 3. Change only the referenced rule, interface unchanged
new "3. change only rule direction to out (interface unchanged)"
edit "<system xmlns=\"urn:example:test\"><policies><policy><name>foo</name><rules><rule><sequence>1</sequence><direction>out</direction></rule></rules></policy></policies></system>"
fail_commit

# 4. Add a new out rule to the referenced policy, interface unchanged
new "4. add a second rule with direction out (interface unchanged)"
edit "<system xmlns=\"urn:example:test\"><policies><policy><name>foo</name><rules><rule><sequence>2</sequence><direction>out</direction></rule></rules></policy></policies></system>"
fail_commit

# 5. Re-point the interface to another policy with an out rule
new "5. add policy bar with out rule, commit ok (not referenced)"
edit "<system xmlns=\"urn:example:test\"><policies><policy><name>bar</name><rules><rule><sequence>1</sequence><direction>out</direction></rule></rules></policy></policies></system>"
ok_commit

new "5. point tunnel0 to bar"
edit "<system xmlns=\"urn:example:test\"><interfaces><interface><if-name>tunnel0</if-name><policy>bar</policy></interface></interfaces></system>"
fail_commit

# 6. Non-tunnel interface may use a policy with an out rule
new "6. eth0 referring to bar (out rule) is ok"
edit "<system xmlns=\"urn:example:test\"><interfaces><interface><if-name>eth0</if-name><policy>bar</policy></interface></interfaces></system>"
ok_commit

# 7. Empty leafref value: deref() refers to the policy with empty name
new "7. add policy with empty name and out rule, tunnel1 with empty policy"
edit "<system xmlns=\"urn:example:test\"><policies><policy><name/><rules><rule><sequence>1</sequence><direction>out</direction></rule></rules></policy></policies><interfaces><interface><if-name>tunnel1</if-name><policy/></interface></interfaces></system>"
fail_commit

if [ $BE -ne 0 ]; then
    new "Kill backend"
    stop_backend -f $cfg
fi

rm -rf $dir

new "endtest"
endtest
