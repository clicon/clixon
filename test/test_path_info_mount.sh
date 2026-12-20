#!/usr/bin/env bash
# rpc config-path-info on RFC 8528 YANG schema mount-points that are not mounted yet
# A mount-point is mounted when it exists in the datastore. config-path-info must
# also be able to mount it on demand, for example to create the first entry below it:
# 1. When no mount-point exists in the datastore
# 2. When another mount-point with other YANG modules is already mounted. The yang-spec of the
#    specific mount-point must be used, not the one of the already mounted mount-point.
# 3. The same for the xpath form of config-path-info, also when both mount-points are mounted.
# Two mount-points are used, named as the revision they mount: 2023-01-01 and 2024-01-01.
# The backend is started with -R which makes it use the key of the list enclosing the
# mount-point as revision in the mounted yang-library.
# The 2024-01-01 revision has an extra top-level container "extra" that does not exist in the
# 2023-01-01 revision.

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf.xml
fyang=$dir/clixon-example.yang
fyang0=$dir/clixon-mount0@2023-01-01.yang
fyang1=$dir/clixon-mount0@2024-01-01.yang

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
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_DIR>/usr/local/lib/$APPNAME/backend</CLICON_BACKEND_DIR>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>$dir</CLICON_XMLDB_DIR>
  <CLICON_VALIDATE_STATE_XML>true</CLICON_VALIDATE_STATE_XML>
  <CLICON_YANG_SCHEMA_MOUNT>true</CLICON_YANG_SCHEMA_MOUNT>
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
      container mnt {
        presence "Otherwise mount-point is not visible";
        yangmnt:mount-point "mylabel"{
          description "Root for other yang models";
        }
      }
    }
  }
}
EOF

cat <<EOF > $fyang0
module clixon-mount0{
  yang-version 1.1;
  namespace "urn:example:mount0";
  prefix m0;
  revision 2023-01-01;
  container mymount0{
    list mylist0{
      key name0;
      leaf name0{
        type string;
      }
    }
  }
}
EOF

# Same module name and namespace as $fyang0 but a later revision with an extra container
cat <<EOF > $fyang1
module clixon-mount0{
  yang-version 1.1;
  namespace "urn:example:mount0";
  prefix m0;
  revision 2024-01-01;
  container extra{
    leaf value{
      type string;
    }
  }
  container mymount0{
    list mylist0{
      key name0;
      leaf name0{
        type string;
      }
    }
  }
}
EOF

# api-paths and xpaths below the two mount-points
MNT0=/clixon-example:top/mylist=2023-01-01/mnt
MNT1=/clixon-example:top/mylist=2024-01-01/mnt
XMNT0="/ex:top/ex:mylist[ex:name='2023-01-01']/ex:mnt"
XMNT1="/ex:top/ex:mylist[ex:name='2024-01-01']/ex:mnt"
NSC="<namespace-context><namespace><prefix>ex</prefix><ns>urn:example:clixon</ns></namespace><namespace><prefix>m0</prefix><ns>urn:example:mount0</ns></namespace></namespace-context>"

new "test params: -f $cfg"

if [ $BE -ne 0 ]; then
    new "kill old backend"
    sudo clixon_backend -zf $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s init -f $cfg -- -m clixon-mount0 -M urn:example:mount0 -R"
    start_backend -s init -f $cfg -- -m clixon-mount0 -M urn:example:mount0 -R
fi

new "wait backend"
wait_backend

# 1. No mount-point exists in the datastore
new "netconf config-path-info api-path below mount-point, empty datastore"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><api-path>$MNT0/clixon-mount0:mymount0/mylist0=a</api-path></config-path-info></rpc>" "<module xmlns=\"http://clicon.org/lib\">clixon-mount0</module>" ""

new "netconf config-path-info element that does not exist in the mounted yang, expect error"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><api-path>$MNT0/clixon-mount0:nosuch</api-path></config-path-info></rpc>" "<error-tag>unknown-element</error-tag>"

new "netconf config-path-info path only in revision 2023-01-01, 2024-01-01 element, expect error"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><api-path>$MNT0/clixon-mount0:extra/value</api-path></config-path-info></rpc>" "<error-tag>unknown-element</error-tag>"

if [ $BE -ne 0 ]; then
    new "restart backend, nothing is mounted"
    stop_backend -f $cfg
    start_backend -s init -f $cfg -- -m clixon-mount0 -M urn:example:mount0 -R
fi

new "wait backend"
wait_backend

new "netconf config-path-info xpath below mount-point, empty datastore"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><xpath>$XMNT0/m0:mymount0/m0:mylist0[m0:name0='a']</xpath>$NSC</config-path-info></rpc>" "<module xmlns=\"http://clicon.org/lib\">clixon-mount0</module>"

# 2. Another mount-point with other YANG is mounted
new "Add mount-point 2023-01-01 only"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><top xmlns=\"urn:example:clixon\"><mylist><name>2023-01-01</name><mnt/></mylist></top></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "netconf commit"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><commit/></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "netconf config-path-info api-path below mounted mount-point 2023-01-01"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><api-path>$MNT0/clixon-mount0:mymount0/mylist0=a</api-path></config-path-info></rpc>" "<module xmlns=\"http://clicon.org/lib\">clixon-mount0</module>"

new "netconf config-path-info api-path below not mounted mount-point 2024-01-01 using extra container"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><api-path>$MNT1/clixon-mount0:extra/value</api-path></config-path-info></rpc>" "<api-path xmlns=\"http://clicon.org/lib\">/clixon-example:top/mylist=2024-01-01/mnt/clixon-mount0:extra/value</api-path>"

new "netconf config-path-info xpath below not mounted mount-point 2024-01-01 using extra container, api-path in reply"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><xpath>$XMNT1/m0:extra/m0:value</xpath>$NSC</config-path-info></rpc>" "<api-path xmlns=\"http://clicon.org/lib\">/clixon-example:top/mylist=2024-01-01/mnt/clixon-mount0:extra/value</api-path>"

new "Add mount-point 2024-01-01 as well"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><top xmlns=\"urn:example:clixon\"><mylist><name>2024-01-01</name><mnt/></mylist></top></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

new "netconf commit"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><commit/></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

# Both mounted: the yang-spec of the first mounted mount-point must not be used for the second
new "netconf config-path-info xpath below mounted mount-point 2024-01-01 using extra container"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><xpath>$XMNT1/m0:extra/m0:value</xpath>$NSC</config-path-info></rpc>" "<api-path xmlns=\"http://clicon.org/lib\">/clixon-example:top/mylist=2024-01-01/mnt/clixon-mount0:extra/value</api-path>"

new "netconf config-path-info xpath below mounted mount-point 2023-01-01"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><config-path-info $LIBNS><xpath>$XMNT0/m0:mymount0/m0:mylist0[m0:name0='a']</xpath>$NSC</config-path-info></rpc>" "<api-path xmlns=\"http://clicon.org/lib\">/clixon-example:top/mylist=2023-01-01/mnt/clixon-mount0:mymount0/mylist0=a</api-path>"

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
