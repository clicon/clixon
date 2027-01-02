#!/usr/bin/env bash
# Top-level augment order: an augment may target a node that is added by
# another top-level augment. Module/submodule DAG sorting covers import and
# include only, not augment-to-augment dependencies within a module or
# submodule, between submodules of the same main module, or between a
# submodule and its main module. See RFC7950 Sec 7.17.
#
# This script covers all four cases:
# - within the main module (root)
# - within one submodule (augment-order-local)
# - between sibling submodules (augment-order-base and augment-order-deep)
# - between a submodule and its main module (augment-order-cross)

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = "$0" ]; then exit 0; else return 0; fi

APPNAME=example

cfg=$dir/conf_yang.xml
fyang=$dir/augment-order.yang
fsubbase=$dir/augment-order-base.yang
fsubdeep=$dir/augment-order-deep.yang
fsublocal=$dir/augment-order-local.yang
fsubcross=$dir/augment-order-cross.yang
clispec=$dir/clispec
test -d $clispec || mkdir $clispec

cat <<EOF > $cfg
<clixon-config xmlns="http://clicon.org/config">
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_DIR>$dir</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_FILE>$fyang</CLICON_YANG_MAIN_FILE>
  <CLICON_CLISPEC_DIR>$clispec</CLICON_CLISPEC_DIR>
  <CLICON_CLI_DIR>/usr/local/lib/$APPNAME/cli</CLICON_CLI_DIR>
  <CLICON_CLI_MODE>example</CLICON_CLI_MODE>
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>/usr/local/var/$APPNAME</CLICON_XMLDB_DIR>
</clixon-config>
EOF

cat <<EOF > $fyang
module augment-order {
  yang-version 1.1;
  namespace "urn:example:augment-order";
  prefix ao;

  include augment-order-deep;
  include augment-order-base;
  include augment-order-local;
  include augment-order-cross;

  container root;
  container sroot;
  container localroot;
  container crossroot;

  /* Same module: this augment is first in the module, but its target is
   * added by the augment below. It must be applied after that augment.
   */
  augment "/ao:root/ao:child/ao:inner" {
    leaf deep {
      type string;
    }
  }

  augment "/ao:root" {
    container child {
      container inner;
    }
  }

  /* Main module and submodule, both directions: the augment below adds
   * frommain, which the submodule augment-order-cross targets. The main
   * module also targets fromsub, which that submodule adds.
   */
  augment "/ao:crossroot" {
    container frommain;
  }

  augment "/ao:crossroot/ao:fromsub" {
    leaf mainleaf {
      type string;
    }
  }
}
EOF

cat <<EOF > $fsubbase
submodule augment-order-base {
  yang-version 1.1;
  belongs-to augment-order {
    prefix ao;
  }

  augment "/ao:sroot" {
    container sbase;
  }
}
EOF

cat <<EOF > $fsubdeep
submodule augment-order-deep {
  yang-version 1.1;
  belongs-to augment-order {
    prefix ao;
  }

  /* Unprefixed path: all nodes belong to the main module. The main module
   * includes this submodule before augment-order-base, so the target is not
   * present by include order. The canonical path has more segments than the
   * augment that adds sbase.
   */
  augment "/sroot/sbase" {
    leaf sdeep {
      type string;
    }
  }
}
EOF

cat <<EOF > $fsublocal
submodule augment-order-local {
  yang-version 1.1;
  belongs-to augment-order {
    prefix ao;
  }

  /* Both augments are in this submodule. The first targets a node added by
   * the second, so it must be applied after the second.
   */
  augment "/ao:localroot/ao:localchild/ao:localinner" {
    leaf localdeep {
      type string;
    }
  }

  augment "/ao:localroot" {
    container localchild {
      container localinner;
    }
  }
}
EOF

cat <<EOF > $fsubcross
submodule augment-order-cross {
  yang-version 1.1;
  belongs-to augment-order {
    prefix ao;
  }

  /* The main module augment adds frommain. The module DAG orders this
   * submodule before the main module, so the collection order puts this
   * consumer before its provider. The depth sort must apply the main module
   * augment first.
   */
  augment "/ao:crossroot/ao:frommain" {
    leaf subleaf {
      type string;
    }
  }

  /* Adds fromsub, which the main module augment targets. The augment above
   * covers the opposite direction.
   */
  augment "/ao:crossroot" {
    container fromsub;
  }
}
EOF

if [ $BE -ne 0 ]; then     # Bring your own backend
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

new "edit-config leaves added by augments whose targets are added later"
expecteof_netconf "$clixon_netconf -qf $cfg" 0 "$DEFAULTHELLO" "<rpc $DEFAULTNS><edit-config><target><candidate/></target><config><root xmlns=\"urn:example:augment-order\"><child><inner><deep>x</deep></inner></child></root><sroot xmlns=\"urn:example:augment-order\"><sbase><sdeep>y</sdeep></sbase></sroot><localroot xmlns=\"urn:example:augment-order\"><localchild><localinner><localdeep>z</localdeep></localinner></localchild></localroot><crossroot xmlns=\"urn:example:augment-order\"><frommain><subleaf>p</subleaf></frommain><fromsub><mainleaf>q</mainleaf></fromsub></crossroot></config></edit-config></rpc>" "" "<rpc-reply $DEFAULTNS><ok/></rpc-reply>"

if [ $BE -ne 0 ]; then     # Bring your own backend
    new "Kill backend"
    # Check if premature kill
    pid=$(pgrep -u root -f clixon_backend)
    if [ -z "$pid" ]; then
        err "backend already dead"
    fi
    # kill backend
    stop_backend -f $cfg
fi

rm -rf "$dir"

new "endtest"
endtest
