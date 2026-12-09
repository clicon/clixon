/*
  ***** BEGIN LICENSE BLOCK *****

  Copyright (C) 2009-2019 Olof Hagsand
  Copyright (C) 2020-2022 Olof Hagsand and Rubicon Communications, LLC(Netgate)

  This file is part of CLIXON.

  Licensed under the Apache License, Version 2.0 (the "License");
  you may not use this file except in compliance with the License.
  You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

  Unless required by applicable law or agreed to in writing, software
  distributed under the License is distributed on an "AS IS" BASIS,
  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
  See the License for the specific language governing permissions and
  limitations under the License.

  Alternatively, the contents of this file may be used under the terms of
  the GNU General Public License Version 3 or later (the "GPL"),
  in which case the provisions of the GPL are applicable instead
  of those above. If you wish to allow use of your version of this file only
  under the terms of the GPL, and not to allow others to
  use your version of this file under the terms of Apache License version 2, indicate
  your decision by deleting the provisions above and replace them with the
  notice and other provisions required by the GPL. If you do not delete
  the provisions above, a recipient may use your version of this file under
  the terms of any one of the Apache License version 2 or the GPL.

  ***** END LICENSE BLOCK *****

  Custom file as boilerplate appended by clixon_config.h
  These are compile-time options. Runtime options are in clixon-config.yang.
  In general they are kludges and "should be removed" when code is improved
  and not proper system config options.
  Note that clixon_config.h is only included by clixon system files, not automatically by examples
  or apps
  */

#ifndef HAVE_STRNDUP
#define strndup(s, n) clicon_strndup(s, n)
#endif

/*! Cache evaluation of XPath sub-expressions rooted at current() across predicate iterations
 *
 * In expressions like interface[name=current()/../../name], the sub-expression
 * current()/../../name is invariant (depends only on xc_initial) but is re-evaluated
 * once per predicate iteration. Cache these results in the xpath_tree node, keyed on
 * xc_initial, to eliminate redundant traversals in large list predicates.
 */
#define XPATH_CURRENT_OPTIMIZE

/*! Optimize special list key searches in XPath finds
 *
 * Identify xpaths that search for exactly a list key, eg: "y[k='3']" and then call
 * binary search. This only works if "y" has proper yang binding and is sorted by system
 * Dont optimize on "hierarchical" lists such as: a/y[k='3'], where a is another list.
 * Also: with this enabled, xpath_tree_eq wildcards match any expression type (not just
 * literal strings/numbers), allowing the binary search to be used when the
 * key value is current() (evaluated as xml_body of the initial context node).
 */
#define XPATH_LIST_OPTIMIZE

/*! Add explicit search indexes, so that binary search can be made for non-key list indexes
 *
 * This also applies if there are multiple keys and you want to search on only the second for
 * example.
 * There may be some cases where the index vector is not updated, need to verify before
 * enabling this completely.
 * Used in sort-by
 */
#define XML_EXPLICIT_INDEX

/*! Let state data be ordered-by system
 *
 * RFC 7950 is cryptic about this
 * It says in 7.7.7:
 *    This statement (red:The "ordered-by" Statement) is ignored if the list represents
 *    state data,...
 * but it is not clear it is ignored because it should always be ordered-by system?
 * Cant measure any diff on performance with this on using large state lists (500K)
 * clixon-4.4
 */
#define STATE_ORDERED_BY_SYSTEM

/*! Top-symbol in clixon datastores
 *
 * This is traditionally same as NETCONF_INPUT_CONFIG ("config") but can be different
 * If you change this, you need to change test shell variable in lib.sh: DATASTORE_TOP
 * Consider making this an option (but this has bootstrap problems) or configure option
 */
#define DATASTORE_TOP_SYMBOL "config"

/*! If set make an internal redirect if URI path indetifies a directory
 *
 * For example, path is /local, and redirect is 'index.html, the request
 * will be redirected to /local/index.html
 */
#define HTTP_DATA_INTERNAL_REDIRECT "index.html"

/*! If backend is restarted, clients will retry (once) and reconnect
 *
 * But only if the socket is cached, ie was created in the prior message,
 * (which also includes notification subscriptions)
 * This applies to all clients: cli, netconf, restconf, snmp
 * Note, if client has locked or had edits in progress, these will be lost
 * A warning will be logged
 * If not set, client will exit
 */
#define PROTO_RESTART_RECONNECT

/*! Disable top-level prefix for text syntax printing and parsing introduced in 5.8
 *
 * Note this is for showing/saving/printing, it is NOT for parsing/loading.
 * This means that text output can not be parsed and loaded.
 */
#undef TEXT_SYNTAX_NOPREFIX

/*! Reply with HTTP error when HTTP request on HTTPS socket
 *
 * If not set, just close socket and return with TCP reset.
 * If set: Incoming request on an SSL socket is known to be non-TLS.
 * Problematic part is it is not known it is proper non-TLS HTTP, for that it
 * needs parsing/ALPN etc.
 * This is the approx algorithm:
 * s = accept();
 * ssl = SSL_new()
 * if (SSL_accept(ssl) < 0){
 *  if (SSL_get_error(ssl, ) == SSL_ERROR_SSL){
 *    SSL_free(ssl);
 *     // Here "s" is still open and you can reply on the non-ssl underlying socket
 */
#define HTTP_ON_HTTPS_REPLY

/*! Indentation number of spaces for XML, JSON and TEXT pretty-printed output.
 *
 * Consider moving to configure.ac(compile-time) or to clixon-config.yang(run-time)
 */
#define PRETTYPRINT_INDENT 3

/*! Autocli uses/grouping references for top-level
 *
 * Exception of expand-grouping=true in clixon-autocli.yang
 * If enabled do not expand-grouping if a yang uses is directly under module or submodule
 * Disabled does not work today and is temporary and for documentation
 */
#define AUTOCLI_GROUPING_TOPLEVEL_SKIP

/*! Skip uses/grouping references for augment
 *
 * Consider YANG constructs such as:
 *   augment x{
 *     uses y;
 *     <nodes>
 * }
 * If enabled, do not include "uses y" in the augmentation at "x" AND mark all nodes with
 * YANG_FLAG_GROUPING
 * If disabled, include "uses y" in the augmentation AND do NOT mark expaneded nodes with
 * YANG_FLAG_GROUPING.
 * This affects the AUTOCLI expand-grouping=true behavior.
 * Disabled does not work
 */
#define YANG_GROUPING_AUGMENT_SKIP

/*! Use SHA256 (32 bytes) instead of SHA1 (20 bytes)
 *
 * Digest use is not cryptographic use, so SHA1 is enough for now
 */
#undef USE_SHA256

/*! Force add ietf-yang-library@2019-01-04 on all mount-points
 *
 * This is a limitation of of the current implementation
 */
#define YANG_SCHEMA_MOUNT_YANG_LIB_FORCE

/*! For debug, YANG linenr shown in some YANG error-messages
 *
 * If set, report line-numbers in some error-messages (grouping/mandatory key),
 *   However, almost all parsing still reports linenr on error.
 *   Only exception is schema-nodeid sub-parsing
 * Note that this linenr is of the module originally parsed, in case of a grouping it is the linenr of the
 * file originally parsed, and not the linenr of the file where the grouping is used.
 * If not set, reduces memory with 8 bytes per yang-stmt.
 */
#undef YANG_SPEC_LINENR

/*! Effort to clear system-only config data from candidate cache after commit
 *
 * The idea was that the candidate would be re-loaded from file and populated (as running)
 * However, there may be instances where the candidate cache is loaded without YANG binding,
 * such as in xmldb_get0(h, "candidate", YB_NONE,...), whereas running cache is loaded with YANG.
 * This causes xml_cmp to show that the datastores are unequal and may cause a wrong diff, or
 * worse case an overwrite.
 */
#undef SYSTEM_ONLY_CONFIG_CANDIDATE_CLEAR

/*! In full XPath namespace resolve, match even if namespace not resolved
 *
 * In the case of xpath lookup functions (eg xpath_vec_ctx) where nsc is defined, then
 * matching with XML requires equal namespaces.
 * However, some code is OK with the XPATH NSC being unresolved to NULL, even if the XML
 * namespace is defined.
 * This seems wrong and should be changed, but need further investigation
 * @see https://github.com/clicon/clixon/issues/588
 */
#define XPATH_NS_ACCEPT_UNRESOLVED

/*! Default algorithm needs two passes to resolve "when"-protected non-presence containers
 *
 * A non-presence container may be protected by a YANG "when" statement which relies on
 * default values that have not yet been resolved.
 * A more intelligent algorithm is needed
 */
#define XML_DEFAULT_WHEN_TWICE

/*! If set, make optimization of non-presence default container
 *
 * Save the default XML in YANG and reuse next time
 * see xml_default
 */
#define OPTIMIZE_NO_PRESENCE_CONTAINER

/*! Fix startup mem issue of end callback: copy target db before writing to running
 *
 * diff may include default values, but these are removed before put.
 * If diff is read by end callback, they may reference freed nodes.
 * If no problem with patch, remove at next release
 */
#define STARTUP_COMMIT_REORDER

/*! Optimize validation of leafrefs by doing an XPath cache set and binary search
 *
 * First a cache is used for XPath lookup
 * If a path is ../, ../../ etc, keep a cache of previous results
 * If the same, yang/xpath is used, see if the xml object have a common parent,
 * for ../ one level up, for ../../ two levels up, etc
 * If they match, re-use the result of the previous call.
 * This avoids costly XPath lookups if the number of results is large
 * The cache has LEAFREF_OPT_NSLOTS slots (LRU-evicted), not just one: distinct
 * leafref statements (different YANG schema nodes) are typically validated
 * interleaved as the XML tree is walked, so a single-slot cache would be
 * evicted by every other leafref type before it can be reused. Several slots
 * let that interleaving be absorbed instead of forcing a full XPath re-lookup
 * on almost every call.
 * Caveats: This assumes an XPath beginning ../ does not change result
 * if ../ is removed. One could probably construct an XPath that does not
 * behave like this.
 * This is in validation code only, not generic XPath
 *
 * Second, binary instead of linear search is done for results
 * If a result of an XPath lookup contain elements that are part of the same
 * LEAFLIST or LIST AND that list is ordered-by-system, then one can
 * use binary search on that list instead of linear.
 * Caveat: to find out whether all elements are one list a relatively costly
 * loop is made once per yang, this could possibly change and the loop could
 * be improved.
 * Caveat: leafref_opt_search_detect() does not currently check ordered-by
 * system itself, only that all elements share the same YANG node and
 * parent/grandparent; see VALIDATE_PERF_FINDINGS.md.
 */
#define LEAFREF_OPTIMIZE

/*! Enable anydata as child in augments
 *
 * RFC 7950 Sec 7.17 does not include anydata in nodes that can be used within
 * an augment statement. But eg RFC9144 yang-patch/edit augment relies on that.
 * Enable to allow anydata in augments
 */
#define AUGMENT_ALLOW_ANYDATA

/*! Ignore unimplemented XPath functions byreplacing them with true()
 *
 * Some XPath functions are not yet implemented. If set, occurences of those functions
 * are replaced with the "true" function.
 * Otherwise they result in YANG parse error.
 */
#undef XPATH_FUNCTION_NYI_IGNORE

/*! Do not cause error if YANG unique with multiple descendendant nodes.
 *
 * Example from openconfig-network-instance.yang:
 *    list interface {
 *       key "id";
 *       unique "config/interface config/subinterface";
 */
#define YANG_UNIQUE_MULTI_IGNORE

/*! Relax YANG validation for debugging
 *
 * Mainly for debugging but can be useful when bringing up new YANGs, use with care
 * This includes:
 * 1) Accepting mismatching revisions between filename and inside file
 * 2) Implicitly set all YANG "require-instance" as false on all leafrefs
 * 3) Implicitly set all YANG "when" as true everywhere
 * 4) Ignore all missing mandatory elements in XML
 * Note that disabling these validation may make you accept invalid YANGs that may fail with other tools later.
 */
#undef CLIXON_RELAX_VALIDATE

/*! Force RFC 8525 module-set name to "default"
 *
 * This is a backward-compatible mechanism that hardcodes the RFC 8525 yang library module-set name to "default".
 * The RFC does not mandate anything wrt this name.
 * Clixon mounting code uses the name field to distinguish YANG domains, ie the name is a yang domain.
 * In particular, in clixon the YANG domain for the top-level config and data YANG modules should be "top".
 * Default YANG domain for mounted YANGs is "default"
 * But in <7.7 the name of the module-state is hard-coded to "default" which confuses some code, the autocli
 * generation code in particular.
 * By defining this constant, the module-set name is always "default" which keeps backward compatibility
 * Some systems may want to keep this backward-compatible since it changes the yang-lib XML and shuld therefore
 * define this constant.
 */
#undef YANGLIB_MODSET_NAME_DEFAULT

/*! Enable incremental validation, ie only check if subtree has changed
 *
 * Implemented: mandatory, must and minmax/unique
 * Must relies on pre-compute (parse-time) XPath depth analysis
 * Note, only some calls use this since a pre-step is to compute diffs
 */
#define VALIDATE_INCREMENTAL

/*! Derive default namespace from YANG spec instead of per-XML-instance caching
 *
 * For a YANG-bound XML data node without a namespace prefix, the default namespace
 * always equals its own YANG module's namespace (yang_find_mynamespace(x_spec)),
 * so it need not be cached per XML instance in x_ns_cache at all: xml2ns() derives
 * it directly on a cache miss (prefix==NULL, x_spec set) and skips writing a
 * NULL-prefix entry back to that cache.
 *
 * Applies to Y_LEAF/Y_LEAF_LIST/Y_LIST/Y_ANYXML/Y_ANYDATA. Y_CONTAINER is
 * excluded: its union slot is already used by OPTIMIZE_NO_PRESENCE_CONTAINER's
 * no-presence-default cache, so containers keep using the old per-XML-instance
 * cache instead -- which already served them reasonably well, unlike leaves
 * (mostly <=1 child, so they rarely qualified for that cache at all).
 *
 * XML-local prefixed namespaces (xmlns:foo="uri") are unaffected and still
 * cached in x_ns_cache as before.
 * Expected saving: eliminates the x_ns_cache cvec allocation on most leaf and
 * list-entry nodes.
 */
#define OPTMEM_XML_NS_CACHE
