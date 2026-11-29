#!/usr/bin/env bash
# Backend must reap a managed child (restconf) that dies while the backend is
# busy outside poll(), eg in a plugin callback.
# The SIGCHLD handler only sets a flag. If the flag is only checked when poll()
# returns EINTR, a SIGCHLD arriving outside poll() is never acted upon and the
# child stays <defunct> until some other signal interrupts poll().
# Reported with kill -11; kill -9 provokes the same without core dumps.

# Magic line must be first in script (see README.md)
s="$_" ; . ./lib.sh || if [ "$s" = $0 ]; then exit 0; else return 0; fi

# Same restrictions as test_restconf_internal.sh
if [ "${WITH_RESTCONF}" = "native" -a ${HAVE_HTTP1} = false ]; then
    echo "...skipped: Must run with http/1"
    rm -rf $dir
    if [ "$s" = $0 ]; then exit 0; else return 0; fi
fi
if [ "${WITH_RESTCONF}" = "fcgi" ]; then
    echo "...skipped due to new event-loop"
    rm -rf $dir
    if [ "$s" = $0 ]; then exit 0; else return 0; fi
fi

APPNAME=example

cfg=$dir/conf.xml
startupdb=$dir/startup_db
cfile=$dir/sigchld.c
pdir=$dir/plugin
sofile=$pdir/sigchld.so
marker=$dir/slow.started
RCPROTO=http
HVER=1.1

if [ ! -d $pdir ]; then
    mkdir $pdir
fi

cat <<EOF > $cfg
<clixon-config $CONFNS>
  <CLICON_CONFIGFILE>$cfg</CLICON_CONFIGFILE>
  <CLICON_FEATURE>ietf-netconf:startup</CLICON_FEATURE>
  <CLICON_FEATURE>clixon-restconf:allow-auth-none</CLICON_FEATURE>
  <CLICON_YANG_DIR>${YANG_INSTALLDIR}</CLICON_YANG_DIR>
  <CLICON_YANG_MAIN_DIR>$dir</CLICON_YANG_MAIN_DIR>
  <CLICON_BACKEND_DIR>$pdir</CLICON_BACKEND_DIR>
  <CLICON_SOCK>/usr/local/var/run/$APPNAME.sock</CLICON_SOCK>
  <CLICON_BACKEND_PIDFILE>/usr/local/var/run/$APPNAME.pidfile</CLICON_BACKEND_PIDFILE>
  <CLICON_XMLDB_DIR>$dir</CLICON_XMLDB_DIR>
  <CLICON_RESTCONF_INSTALLDIR>/usr/local/sbin</CLICON_RESTCONF_INSTALLDIR>
  <CLICON_BACKEND_RESTCONF_PROCESS>true</CLICON_BACKEND_RESTCONF_PROCESS>
</clixon-config>
EOF

cat <<EOF > $dir/example.yang
module example {
    namespace "urn:example:sigchld";
    prefix ex;
    rpc slow {
        description "Block the backend for a few seconds outside poll()";
    }
}
EOF

cat <<EOF > $startupdb
<${DATASTORE_TOP}>
   <restconf xmlns="http://clicon.org/restconf">
      <enable>true</enable>
      <auth-type>none</auth-type>
      <pretty>false</pretty>
      <debug>$DBG</debug>
      <socket>
         <namespace>default</namespace>
         <address>0.0.0.0</address>
         <port>80</port>
         <ssl>false</ssl>
      </socket>
   </restconf>
</${DATASTORE_TOP}>
EOF

cat <<EOF > $cfile
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <time.h>
#include <signal.h>
#include <unistd.h>
#include <sys/time.h>
#include <sys/syslog.h>

#include <cligen/cligen.h>
#include <clixon/clixon.h>
#include <clixon/clixon_backend.h>

/* Block in the RPC callback, ie outside poll(), so that SIGCHLD arrives here.
 * Resume the sleep if a signal interrupts it. */
static int
slow_rpc(clixon_handle h,
         cxobj        *xe,
         cbuf         *cbret,
         void         *arg,
         void         *regarg)
{
    struct timespec req = {3, 0};
    struct timespec rem;
    int             fd;

    /* Tell the test that the backend is now inside the callback */
    if ((fd = open("$marker", O_CREAT|O_WRONLY, 0644)) >= 0)
        close(fd);
    while (nanosleep(&req, &rem) < 0 && errno == EINTR)
        req = rem;
    cprintf(cbret, "<rpc-reply xmlns=\"%s\"><ok/></rpc-reply>", NETCONF_BASE_NAMESPACE);
    return 0;
}

clixon_plugin_api *clixon_plugin_init(clixon_handle h);

static clixon_plugin_api api = {
    "sigchld",
    clixon_plugin_init,
};

clixon_plugin_api *
clixon_plugin_init(clixon_handle h)
{
    if (rpc_callback_register(h, slow_rpc, NULL, "urn:example:sigchld", "slow") < 0)
        return NULL;
    return &api;
}
EOF

new "compile $cfile"
expectpart "$($CC -g -Wall -rdynamic -fPIC -shared -I/usr/local/include $cfile -o $sofile)" 0 ""

new "kill old restconf"
stop_restconf_pre

new "test params: -s startup -f $cfg"
if [ $BE -ne 0 ]; then
    new "kill old backend"
    sudo clixon_backend -z -f $cfg
    if [ $? -ne 0 ]; then
        err
    fi
    new "start backend -s startup -f $cfg"
    start_backend -s startup -f $cfg
fi

new "wait backend"
wait_backend

new "wait restconf"
wait_restconf

new "get restconf pid"
rpc=$(chunked_framing "<rpc $DEFAULTNS><process-control ${LIBNS}><name>restconf</name><operation>status</operation></process-control></rpc>")
retx=$($clixon_netconf -qef $cfg<<EOF
$DEFAULTHELLO$rpc
EOF
)
rcpid=$(echo "$retx" | grep -Go "<pid $LIBNS>[0-9]*</pid>" | awk -F'[<>]' '{print $3}')
if [ -z "$rcpid" ]; then
    err "restconf pid" "$retx"
fi

new "check restconf $rcpid is a child of the backend"
ppid=$(ps -o ppid= -p $rcpid | tr -d ' ')
bepid=$(cat /usr/local/var/run/$APPNAME.pidfile)
if [ "$ppid" != "$bepid" ]; then
    err1 "parent $bepid" "$ppid"
fi

new "start slow rpc in background"
rm -f $marker
rpc=$(chunked_framing "<rpc $DEFAULTNS><slow xmlns=\"urn:example:sigchld\"/></rpc>")
$clixon_netconf -qef $cfg > $dir/slow.out 2>&1 <<EOF &
$DEFAULTHELLO$rpc
EOF
slowpid=$!

new "wait for backend to enter slow rpc callback"
for i in $(seq 1 20); do
    if [ -f $marker ]; then
        break
    fi
    sleep 0.2
done
if [ ! -f $marker ]; then
    err "backend in slow callback" "no marker $marker"
fi

new "kill -9 restconf $rcpid while backend is outside poll()"
sudo kill -9 $rcpid

new "wait for slow rpc to finish"
wait $slowpid
expectpart "$(cat $dir/slow.out)" 0 "<ok/>"

# Let the backend return to its event loop
sleep 1

new "restconf $rcpid is reaped, not <defunct>"
stat=$(ps -o stat= -p $rcpid | tr -d ' ')
if [ -n "$stat" ]; then
    err1 "no process $rcpid" "process $rcpid state: $stat"
fi

new "process-control status is stopped"
rpc=$(chunked_framing "<rpc $DEFAULTNS><process-control ${LIBNS}><name>restconf</name><operation>status</operation></process-control></rpc>")
retx=$($clixon_netconf -qef $cfg<<EOF
$DEFAULTHELLO$rpc
EOF
)
expectpart "$retx" 0 "<status $LIBNS>stopped</status>"

if [ $BE -ne 0 ]; then
    new "Kill backend"
    pid=$(pgrep -u root -f clixon_backend)
    if [ -z "$pid" ]; then
        err "backend already dead"
    fi
    stop_backend -f $cfg
fi
stop_restconf
rm -rf $dir
new "endtest"
endtest
