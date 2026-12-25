/*
 *
  ***** BEGIN LICENSE BLOCK *****
 
  Copyright (C) 2009-2016 Olof Hagsand and Benny Holmgren
  Copyright (C) 2017-2019 Olof Hagsand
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
  use your version of this file under the terms of Apache License version 2, 
  indicate your decision by deleting the provisions above and replace them with
  the  notice and other provisions required by the GPL. If you do not delete
  the provisions above, a recipient may use your version of this file under
  the terms of any one of the Apache License version 2 or the GPL.

  ***** END LICENSE BLOCK *****
 */

#ifdef HAVE_CONFIG_H
#include "clixon_config.h"
#endif

#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdlib.h>
#include <errno.h>
#include <ctype.h>

#include <cligen/cligen.h>

/* clixon */
#include "clixon_queue.h"
#include "clixon_hash.h"
#include "clixon_handle.h"
#include "clixon_string.h"
#include "clixon_yang.h"
#include "clixon_xml.h"
#include "clixon_err.h"
#include "banned.h"

/*! Split string into a vector based on character delimiters. Using malloc
 *
 * The given string is split into a vector where the delimiter can be
 * _any_ of the characters in the specified delimiter string. 
 *
 * The vector returned is one single memory block that must be freed
 * by the caller
 *
 * @code
 *   char **vec = NULL;
 *   char  *v;
 *   int    nvec;
 *   if ((vec = clixon_strsep1("/home/user/src/clixon", "/", &nvec)) == NULL)
 *     err;
 *   for (i=0; i<nvec; i++){
 *     v = vec[i]; 
 *     ...
 *   }
 *   free(vec); 
 * @endcode
 * @param[in]   string     String to be split
 * @param[in]   delim      String of delimiter characters
 * @param[out]  nvec       Number of entries in returned vector
 * @retval      vec        Vector of strings. NULL terminated. Free after use
 * @retval      NULL       Error * 
 * @see clixon_strsplit
 */
char **
clixon_strsep1(const char *string,
               const char *delim,
               int        *nvec0)
{
    char      **vec = NULL;
    char       *ptr;
    char       *p;
    int         nvec = 1;
    int         i;
    size_t      siz;
    const char *s;

    if ((s = string)==NULL)
        goto done;
    while (*s){
        if (strchr(delim, *s) != NULL)
            nvec++;
        s++;
    }
    /* alloc vector and append copy of string */
    siz = (nvec+1)* sizeof(char*) + strlen(string)+1;
    if ((vec = (char**)malloc(siz)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(vec, 0, siz);
    ptr = (char*)vec + (nvec+1)* sizeof(char*); /* this is where ptr starts */
    memcpy(ptr, string, strlen(string)+1);
    i = 0;
    while ((p = strsep(&ptr, delim)) != NULL)
        vec[i++] = p;
    *nvec0 = nvec;
 done:
    return vec;
}

/*! Split string using start and stop delimiter strings usable for variable substitution
 *
 * Example: "foo ${NAME} bar"
 * where delim1="${" and delim2="}"
 * returns vec: "foo ", "NAME", "bar"
 * Both delim1 and delim2 must match
 * @param[in]  str     Input string, can be modified
 * @param[in]  delim1  prefix delimiter string
 * @param[in]  delim2  postfix delimiter string
 * @param[out] cvp     Created cligen variable vector, deallocate w cvec_free
 * @retval     0       OK
 * @retval    -1       Error
 */
int
clixon_strsep2(char       *str,
               const char *delim1,
               const char *delim2,
               char     ***vcp,
               int        *nvec)
{
    int    retval = -1;
    size_t sz;
    char **vec = NULL;
    char  *s1;
    char  *s2;
    int    nr = 0;
    char  *ptr = NULL;
    int    i;

    s1 = str;
    while ((s1 = strstr(s1, delim1)) != NULL){
        if ((s2 = strstr(s1+strlen(delim1), delim2)) == NULL)
            break; /* no closing delimiter: no more complete pairs possible */
        nr += 2;
        s1 = s2 + strlen(delim2);
    }
    /* alloc vector and append copy of string */
    sz = (nr+1)* sizeof(char*) + strlen(str)+1;
    if ((vec = (char**)malloc(sz)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(vec, 0, sz);
    ptr = (char*)vec + (nr+1)* sizeof(char*); /* this is where ptr starts */
    memcpy(ptr, str, strlen(str)+1);
    i = 0;
    s1 = ptr;
    vec[i++] = ptr;
    while ((s1 = strstr(s1, delim1)) != NULL){
        if ((s2 = strstr(s1+strlen(delim1), delim2)) == NULL)
            break; /* no closing delimiter: no more complete pairs possible */
        *s1 = '\0';
        *s2 = '\0';
        vec[i++] = s1 + strlen(delim1);
        vec[i++] = s2 + strlen(delim2);
        s1 = s2 + strlen(delim2);
    }
    *vcp = vec;
    *nvec = i;
    retval = 0;
 done:
    return retval;
}

/*! Split string into a vector based on char delimiters. Using malloc
 *
 * Like clixon_strsep1 but iterates over delimiters so that a sequence of
 * delimiters is treated as one
 * @endcode
 * @param[in]   string     String to be split
 * @param[in]   delim      String of delimiter characters
 * @param[out]  nvec       Number of entries in returned vector
 * @retval      vec        Vector of strings. NULL terminated. Free after use
 * @retval      NULL       Error *
 * @see clixon_strsplit
 */
char **
clixon_strsep3(const char *string,
               const char *delim,
               int        *nvec0)
{
    char      **vec = NULL;
    char       *ptr;
    char       *p;
    int         nvec = 1;
    int         i;
    size_t      siz;
    const char *s;
    int         prev;

    if ((s = string)==NULL)
        goto done;
    prev = 0;
    while (*s){
        if ( strchr(delim, *s) != NULL){
            if (!prev)
                nvec++;
            prev = 1;
        }
        else
            prev = 0;
        s++;
    }
    /* alloc vector and append copy of string */
    siz = (nvec+1)* sizeof(char*) + strlen(string)+1;
    if ((vec = (char**)malloc(siz)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(vec, 0, siz);
    ptr = (char*)vec + (nvec+1)* sizeof(char*); /* this is where ptr starts */
    memcpy(ptr, string, strlen(string)+1);
    i = 0;
    while ((p = strsep(&ptr, delim)) != NULL){
        if (*p != '\0')
            vec[i++] = p;
    }
    *nvec0 = nvec;
 done:
    return vec;
}

/*! Concatenate elements of a string array into a string. 
 *
 * An optional delimiter string can be specified which will be inserted between 
 * each element. 
 * @param[in] argc   Number of elements in argv
 * @param[in] argv   Vector of string arguments
 * @param[in] delim  Delimiter
 * @retval    str    Joined string. Free after use.
 * @retval    NULL   Failure
 */
char *
clicon_strjoin(int         argc,
               char *const argv[],
               const char *delim)
{
    int i;
    int len;
    char *str;

    len = 0;
    for (i = 0; i < argc; i++)
        len += strlen(argv[i]);
    if (delim)
        len += (strlen(delim) * argc);
    len += 1; /* '\0' */
    if ((str = malloc(len)) == NULL)
        return NULL;
    memset(str, '\0', len);
    for (i = 0; i < argc; i++) {
        if (i != 0 && delim)
            strncat(str, delim, len - strlen(str));
        strncat(str, argv[i], len - strlen(str));
    }
    return str;
}

/*! Join two string with delimiter.
 *
 * @param[in] str1   string 1 (will be freed) (optional)
 * @param[in] del    delimiter string (not freed) cannot be NULL (but "")
 * @param[in] str2   string 2 (not freed) mandatory
 * @see clicon_strjoin
 * This is somewhat of a special case.
 */
char*
clixon_string_del_join(char       *str1,
                       const char *del,
                       const char *str2)
{
    char *str;
    int   len;

    if (str2 == NULL){
        clixon_err(OE_UNIX, EINVAL, "str2 is NULL");
        return NULL;
    }
    len = strlen(str2) + 1;
    if (str1)
        len += strlen(str1);
    len += strlen(del);
    if ((str = malloc(len)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        return NULL;
    }
    snprintf(str, len, "%s%s%s", (str1 ? str1 : ""), del, str2);
    if (str1)
        free(str1);
    return str;
}

/*! Split a string once into two parts: prefix and suffix
 *
 * @param[in]  string
 * @param[in]  delim
 * @param[out] prefix  If non-NULL, return malloced string, or NULL.
 * @param[out] suffix  If non-NULL, return malloced identifier.
 * @retval     0       OK
 * @retval    -1       Error
 * @code
 *    char      *a = NULL;
 *    char      *b = NULL;
 *    if (clixon_strsplit(nodeid, ':', &a, &b) < 0)
 *       goto done;
 *    if (a)
 *       free(a);
 *    if (b)
 *       free(b);
 * @note caller need to free prefix and suffix after use
 * @see clixon_strsep1  not just single split
 */
int
clixon_strsplit(const char *string,
                const int   delim,
                char      **prefix,
                char      **suffix)
{
    int   retval = -1;
    const char *str;

    if ((str = strchr(string, delim)) == NULL){
        if (suffix && (*suffix = strdup(string)) == NULL){
            clixon_err(OE_YANG, errno, "strdup");
            goto done;
        }
    }
    else {
        if (prefix){
            if ((*prefix = strdup(string)) == NULL){
                clixon_err(OE_YANG, errno, "strdup");
                goto done;
            }
            (*prefix)[str-string] = '\0';
        }
        str++;
        if (suffix && (*suffix = strdup(str)) == NULL){
            clixon_err(OE_YANG, errno, "strdup");
            goto done;
        }
    }
    retval = 0;
 done:
    return retval;
}

static int
uri_unreserved(unsigned char in)
{
    switch(in) {
    case '0': case '1': case '2': case '3': case '4':
    case '5': case '6': case '7': case '8': case '9':
    case 'a': case 'b': case 'c': case 'd': case 'e':
    case 'f': case 'g': case 'h': case 'i': case 'j':
    case 'k': case 'l': case 'm': case 'n': case 'o':
    case 'p': case 'q': case 'r': case 's': case 't':
    case 'u': case 'v': case 'w': case 'x': case 'y': case 'z':
    case 'A': case 'B': case 'C': case 'D': case 'E':
    case 'F': case 'G': case 'H': case 'I': case 'J':
    case 'K': case 'L': case 'M': case 'N': case 'O':
    case 'P': case 'Q': case 'R': case 'S': case 'T':
    case 'U': case 'V': case 'W': case 'X': case 'Y': case 'Z':
    case '-': case '.': case '_': case '~':
        return 1;
    default:
        break;
    }
    return 0;
}

/*! Percent encoding according to RFC 3986 URI Syntax
 *
 * @param[out]  encp   Encoded malloced output string
 * @param[in]   fmt    Not-encoded input string (stdarg format string)
 * @param[in]   ...    stdarg variable parameters
 * @retval      0      OK
 * @retval     -1      Error
 * @code
 *  char *enc;
 *  if (uri_percent_encode(&enc, "formatstr: <>= %s", "substr<>") < 0)
 *    err;
 *  if(enc)
 *    free(enc);
 * @endcode
 * @see RFC 3986 Uniform Resource Identifier (URI): Generic Syntax
 * @see uri_percent_decode
 * @see xml_chardata_encode
 */
int
uri_percent_encode(char **encp,
                   const char *fmt, ...)
{
    int     retval = -1;
    char   *str = NULL;  /* Expanded format string w stdarg */
    char   *enc = NULL;
    int     fmtlen;
    size_t  len;
    int     i, j;
    va_list args;

    /* Two steps: (1) read in the complete format string */
    va_start(args, fmt); /* dryrun */
    fmtlen = vsnprintf(NULL, 0, fmt, args) + 1;
    va_end(args);
    if ((str = malloc(fmtlen)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(str, 0, fmtlen);
    va_start(args, fmt); /* real */
    vsnprintf(str, fmtlen, fmt, args);
    va_end(args);
    /* Now str is the combined fmt + ...
     * Step (2) encode and expand str --> enc
     * This is max */
    len = strlen(str)*3+1;
    if ((enc = malloc(len)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(enc, 0, len);
    len = strlen(str);
    j = 0;
    for (i=0; i<len; i++){
        if (uri_unreserved(str[i]))
            enc[j++] = str[i];
        else{
            snprintf(&enc[j], 4, "%%%02X", str[i]&0xff);
            j += 3;
        }
    }
    *encp = enc;
    retval = 0;
 done:
    if (str)
        free(str);
    if (retval < 0 && enc)
        free(enc);
    return retval;
}

/*! Percent decoding according to RFC 3986 URI Syntax
 *
 * @param[in]   enc    Encoded input string     
 * @param[out]  strp   Decoded malloced output string. Deallocate with free()
 * @retval      0      OK
 * @retval     -1      Error
 * @see RFC 3986 Uniform Resource Identifier (URI): Generic Syntax
 * @see uri_percent_encode
 */
int
uri_percent_decode(const char *enc,
                   char      **strp)
{
    int    retval = -1;
    char  *str = NULL;
    int    i;
    int    j;
    char   hstr[3];
    size_t len;
    char  *ptr;

    if (enc == NULL){
        clixon_err(OE_UNIX, EINVAL, "enc is NULL");
        goto done;
    }
    /* This is max */
    len = strlen(enc)+1;
    if ((str = malloc(len)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(str, 0, len);
    len = strlen(enc);
    j = 0;
    for (i=0; i<len; i++){
        if (enc[i] == '%' && strlen(enc)-i > 2 &&
            isxdigit(enc[i+1]) && isxdigit(enc[i+2])){
            hstr[0] = enc[i+1];
            hstr[1] = enc[i+2];
            hstr[2] = 0;
            str[j] = strtoul(hstr, &ptr, 16);
            i += 2;
        }
        else
            str[j] = enc[i];
        j++;
    }
    str[j++] = '\0';
    *strp = str;
    retval = 0;
 done:
    return retval;
}

/*! Base64 encode a buffer into a newly malloc'd NUL-terminated string
 *
 * @param[in]  in     Input buffer (may contain arbitrary bytes)
 * @param[in]  inlen  Length of in
 * @param[out] outp   Encoded, NUL-terminated string, malloc'd by this function, free with free()
 * @retval     0      OK
 * @retval    -1      Error
 * @see RFC 4648 The Base16, Base32, and Base64 Data Encodings
 * @see clixon_base64_decode
 */
int
clixon_base64_encode(const char *in,
                     size_t      inlen,
                     char      **outp)
{
    static const char alphabet[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    int      retval = -1;
    char    *out = NULL;
    size_t   outlen;
    size_t   i;
    size_t   j;
    uint32_t buf;
    int      bits;

    if (in == NULL || outp == NULL){
        clixon_err(OE_UNIX, EINVAL, "in or outp is NULL");
        goto done;
    }
    outlen = ((inlen + 2) / 3) * 4;
    if ((out = malloc(outlen + 1)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    j = 0;
    buf = 0;
    bits = 0;
    for (i=0; i<inlen; i++){
        buf = (buf << 8) | (unsigned char)in[i];
        bits += 8;
        while (bits >= 6){
            bits -= 6;
            out[j++] = alphabet[(buf >> bits) & 0x3f];
        }
    }
    if (bits > 0)
        out[j++] = alphabet[(buf << (6 - bits)) & 0x3f];
    while (j % 4 != 0)
        out[j++] = '=';
    out[j] = '\0';
    *outp = out;
    retval = 0;
 done:
    return retval;
}

/*! Base64 decode a NUL-terminated string into a newly malloc'd buffer
 *
 * @param[in]  in    Base64-encoded input string, '=' padded
 * @param[out] outp  Decoded data, NUL-terminated, malloc'd by this function, free with free()
 * @retval     0     OK
 * @retval    -1     Malformed base64 input
 * @see RFC 4648 The Base16, Base32, and Base64 Data Encodings
 * @see clixon_base64_encode
 */
int
clixon_base64_decode(const char *in,
                     char      **outp)
{
    static const char alphabet[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    int         retval = -1;
    char       *out = NULL;
    size_t      i;
    size_t      j;
    size_t      len;
    const char *p;
    uint32_t    buf;
    int         bits;

    if (in == NULL || outp == NULL){
        clixon_err(OE_UNIX, EINVAL, "in or outp is NULL");
        goto done;
    }
    len = strlen(in);
    if ((out = malloc((len/4+1)*3 + 1)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    j = 0;
    buf = 0;
    bits = 0;
    for (i=0; i<len; i++){
        if (in[i] == '=')
            break; /* padding: end of data */
        if ((p = strchr(alphabet, in[i])) == NULL)
            goto done; /* malformed base64 */
        buf = (buf << 6) | (uint32_t)(p - alphabet);
        bits += 6;
        if (bits >= 8){
            bits -= 8;
            out[j++] = (char)((buf >> bits) & 0xff);
        }
    }
    out[j] = '\0';
    *outp = out;
    retval = 0;
 done:
    if (retval < 0 && out)
        free(out);
    return retval;
}

/*! Encode escape characters according to XML definition
 *
 * @param[out]  encp   Encoded malloced output string
 * @param[in]   quote  Also encode ' and " (eg for attributes)
 * @param[in]   fmt    Not-encoded input string (stdarg format string)
 * @param[in]   ...    stdarg variable parameters
 * @retval      0      OK
 * @retval     -1      Error
 * @code
 *   char *encstr = NULL;
 *   if (xml_chardata_encode(&encstr, 0, "fmtstr<>& %s", "substr<>") < 0)
 *      err;
 *   if (encstr)
 *      free(encstr);
 * @endcode
 * Essentially encode as follows:
 *     & -> "&amp;"   must
 *     < -> "&lt;"    must
 *     > -> "&gt;"    must for backward compatibility
 *     ' -> "&apos;"  may
 *     " -> "&quot;"  may
 * @see https://www.w3.org/TR/2008/REC-xml-20081126/#syntax chapter 2.6
 * @see uri_percent_encode
 * @see AMPERSAND mode in clixon_xml_parse.l, implicit decoding
 * @see xml_chardata_cbuf_append for a specialized version
 * @see xml_chardata_decode for decoding
 */
int
xml_chardata_encode(char      **escp,
                    int         quote,
                    const char *fmt,...)
{
    int     retval = -1;
    char   *str = NULL;  /* Expanded format string w stdarg */
    int     fmtlen;
    char   *esc = NULL;
    int     l;
    int     len;
    int     i, j;
    int     cdata; /* when set, skip encoding */
    va_list args;
    size_t  slen;

    /* Two steps: (1) read in the complete format string */
    va_start(args, fmt); /* dryrun */
    fmtlen = vsnprintf(NULL, 0, fmt, args) + 1;
    va_end(args);
    if ((str = malloc(fmtlen)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(str, 0, fmtlen);
    va_start(args, fmt); /* real */
    vsnprintf(str, fmtlen, fmt, args);
    va_end(args);
    /* Now str is the combined fmt + ...
     * Step (2) encode and expand str --> enc
     * First compute length (do nothing) */
    len = 0; cdata = 0;
    slen = strlen(str);
    for (i=0; i<slen; i++){
        if (cdata){
            if (strncmp(&str[i], "]]>", strlen("]]>")) == 0){
                cdata = 0;
                len += 3;
                i += 2;
            }
            else
                len++;
        }
        else
            switch (str[i]){
            case '&':
                len += strlen("&amp;");
                break;
            case '<':
                if (strncmp(&str[i], "<![CDATA[", strlen("<![CDATA[")) == 0){
                    len++;
                    cdata++;
                }
                else
                    len += strlen("&lt;");
                break;
            case '>':
                len += strlen("&gt;");
                break;
            case '\'':
                if (quote)
                    len += strlen("&apos;");
                else
                    len++;
            break;
            case '"':
                if (quote)
                    len += strlen("&quot;");
                else
                    len++;
                break;
            default:
                len++;
            }
    }
    len++; /* trailing \0 */
    /* We know length, allocate encoding buffer  */
    if ((esc = malloc(len)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(esc, 0, len);
    /* Same code again, but now actually encode into output buffer */
    j = 0; cdata = 0;
    slen = strlen(str);
    for (i=0; i<slen; i++){
        if (cdata){
            if (strncmp(&str[i], "]]>", strlen("]]>")) == 0){
                cdata = 0;
                esc[j++] = str[i++];
                esc[j++] = str[i++];
            }
            esc[j++] = str[i];
        }
        else
        switch (str[i]){
        case '&':
            if ((l=snprintf(&esc[j], 6, "&amp;")) < 0){
                clixon_err(OE_UNIX, errno, "snprintf");
                goto done;
            }
            j += l;
            break;
        case '<':
            if (strncmp(&str[i], "<![CDATA[", strlen("<![CDATA[")) == 0){
                esc[j++] = str[i];
                cdata++;
                break;
            }
            if ((l=snprintf(&esc[j], 5, "&lt;")) < 0){
                clixon_err(OE_UNIX, errno, "snprintf");
                goto done;
            }
            j += l;
            break;
        case '>':
            if ((l=snprintf(&esc[j], 5, "&gt;")) < 0){
                clixon_err(OE_UNIX, errno, "snprintf");
                goto done;
            }
            j += l;
            break;
        case '\'':
            if (quote){
                if ((l=snprintf(&esc[j], 7, "&apos;")) < 0){
                    clixon_err(OE_UNIX, errno, "snprintf");
                    goto done;
                }
                j += l;
            }
            else
                esc[j++] = str[i];
            break;
        case '"':
            if (quote){
                if ((l=snprintf(&esc[j], 7, "&quot;")) < 0){
                    clixon_err(OE_UNIX, errno, "snprintf");
                    goto done;
                }
                j += l;
            }
            else
                esc[j++] = str[i];
            break;
        default:
            esc[j++] = str[i];
        }
    }
    *escp = esc;
    retval = 0;
 done:
    if (str)
        free(str);
    if (retval < 0 && esc)
        free(esc);
    return retval;
}

/*! Escape characters according to XML definition and append to cbuf
 *
 * @param[in]   cb     CLIgen buf
 * @param[in]   quote  Also encode ' and " (eg for attributes)
 * @param[in]   str    Not-encoded input string
 * @retdata     0      OK
 * @see xml_chardata_encode for the generic function
 */
int
xml_chardata_cbuf_append(cbuf       *cb,
                         int         quote,
                         const char *str)
{
    int    retval = -1;
    int    i;
    int    cdata; /* when set, skip encoding */
    size_t len;

    /* The original of this code is in xml_chardata_encode */
    /* Step: encode and expand str --> enc */
    /* Same code again, but now actually encode into output buffer */
    cdata = 0;
    len = strlen(str);
    for (i=0; i<len; i++){
        if (cdata){
            if (strncmp(&str[i], "]]>", strlen("]]>")) == 0){
                cdata = 0;
                cbuf_append(cb, str[i++]);
                cbuf_append(cb, str[i++]);
            }
            cbuf_append(cb, str[i]);
        }
        else
            switch (str[i]){
            case '&':
                cbuf_append_str(cb, "&amp;");
                break;
            case '<':
                if (strncmp(&str[i], "<![CDATA[", strlen("<![CDATA[")) == 0){
                    cbuf_append(cb, str[i]);
                    cdata++;
                    break;
                }
                cbuf_append_str(cb, "&lt;");
                break;
            case '>':
                cbuf_append_str(cb, "&gt;");
                break;
            case '\'':
                if (quote)
                    cbuf_append_str(cb, "&apos;");
                else
                    cbuf_append(cb, str[i]);
                break;
            case '"':
                if (quote)
                    cbuf_append_str(cb, "&quot;");
                else
                    cbuf_append(cb, str[i]);
                break;
            default:
                cbuf_append(cb, str[i]);
            }
    }
    retval = 0;
    return retval;
}

/*! xml decode &...; 
 *
 * @param[in]     str Input string on the form &..; with & stripped
 * @param[out]    ch  Decoded character 
 * @param[in,out] ip
 * @retval        1   OK and identified a decoding
 * @retval        0   OK No identified decoding
 * @retval       -1   Error
 */
static int
xml_chardata_decode_ampersand(char *str,
                              char *ch,
                              int  *ip)
{
    int      retval = -1;
    char    *semi;
    char    *p;
    size_t   len;
    uint32_t code;
    cbuf    *cb = NULL;
    int      ret;

    if ((semi = strchr(str, ';')) == NULL)
        goto fail;
    *semi = '\0';
    len = strlen(str);
    p = str;
    if (strcmp(p, "amp") == 0)
        *ch = '&';
    else if (strcmp(p, "lt") == 0)
        *ch = '<';
    else if (strcmp(p, "gt") == 0)
        *ch = '>';
    else if (strcmp(p, "apos") == 0)
        *ch = '\'';
    else if (strcmp(p, "quot") == 0)
        *ch = '"';
    else if (len > 0 && *p == '#'){
        p++;
        if ((cb = cbuf_new()) == NULL){
            clixon_err(OE_UNIX, errno, "parse_uint32");
            goto done;
        }
        if (len > 1 && *p == 'x'){
            cprintf(cb, "0x");
            p++;
        }
        cprintf(cb, "%s", p);
        if ((ret = parse_uint32(cbuf_get(cb), &code, NULL)) < 0){
            clixon_err(OE_UNIX, errno, "parse_uint32");
            goto done;
        }
        if (ret == 0){
            goto fail;
        }
        *ch = code;
    }
    else
        goto fail;
    *ip += len+1;
    retval = 1;
 done:
    if (cb)
        cbuf_free(cb);
    return retval;
 fail:
    retval = 0;
    if (semi)
        *semi = ';';
    goto done;
}

/*! Decode escape characters according to XML definition
 *
 * @param[out] decp  Decoded malloced output string
 * @param[in]  fmt   Encoded input string (stdarg format string)
 * @retval     0     OK
 * @retval    -1     Error
 * @see xml_chardata_encode for encoding
 */
int
xml_chardata_decode(char      **decp,
                    const char *fmt,...)
{
    int     retval = -1;
    char   *str = NULL;  /* Expanded encoded format string w stdarg */
    char   *dec = NULL;
    int     fmtlen;
    va_list args;
    size_t  slen;
    int     i;
    int     j;
    char    ch;
    int     ret;

    /* Two steps: (1) read in the complete format string */
    va_start(args, fmt); /* dryrun */
    fmtlen = vsnprintf(NULL, 0, fmt, args) + 1;
    va_end(args);
    if ((str = malloc(fmtlen)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    memset(str, 0, fmtlen);
    va_start(args, fmt); /* real */
    vsnprintf(str, fmtlen, fmt, args);
    va_end(args);
    /* Now str is the combined fmt + ... */

    /* Step (2) decode str --> dec 
     * First allocate decoded string, encoded is always >= larger */
    slen = strlen(str);
    if ((dec = malloc(slen+1)) == NULL){
        clixon_err(OE_UNIX, errno, "malloc");
        goto done;
    }
    j = 0;
    memset(dec, 0, slen+1);
    for (i=0; i<slen; i++){
        ch = str[i];
        switch (ch){
        case '&':
            if ((ret = xml_chardata_decode_ampersand(&str[i+1], &ch, &i)) < 0)
                goto done;
            if (ret == 0)
                dec[j++] = str[i];
            else
                dec[j++] = ch;
            break;
        default:
            dec[j++] = str[i];
        }
    }
    *decp = dec;
    retval = 0;
 done:
    if (str)
        free(str);
    if (retval < 0 && dec)
        free(dec);
    return retval;
}

/*! Split a string into a cligen variable vector using 1st and 2nd delimiter
 * 
 * (1) Split a string into elements delimited by delim1, 
 * (2) split elements into pairs delimited by delim2, 
 * (3) Optionally URI-decode values
 * @param[in]  string String to split
 * @param[in]  delim1 First delimiter char that delimits between elements
 * @param[in]  delim2 Second delimiter char for pairs within an element
 * @param[in]  decode If set, URI decode values. The caller may want to decode, or add another level
 * @param[out] cvp    Created cligen variable vector, deallocate w cvec_free
 * @retval     0      OK
 * @retval    -1      error
 * @code
 * cvec  *cvv = NULL;
 * if (uri_str2cvec("a=b&c=d", '&', '=', 1, &cvv) < 0)
 *   err;
 * @endcode
 *
 * a=b&c=d    ->  [[a,"b"][c,"d"]
 * a&b=       ->  [[a,null][b,""]]  
 * Note difference between empty (CGV_EMPTY) and empty string (CGV_STRING)
 * XXX differentiate between error and null cvec.
 */
int
uri_str2cvec(const char *string,
             const char  delim1,
             const char  delim2,
             int         decode,
             cvec      **cvp)
{
    int     retval = -1;
    char   *s;
    char   *s0 = NULL;;
    char   *val;     /* value */
    char   *valu = NULL;    /* unescaped value */
    char   *snext; /* next element in string */
    cvec   *cvv = NULL;
    cg_var *cv;

    if ((s0 = strdup(string)) == NULL){
        clixon_err(OE_UNIX, errno, "strdup");
        goto err;
    }
    s = s0;
    if ((cvv = cvec_new(0)) ==NULL){
        clixon_err(OE_UNIX, errno, "cvec_new");
        goto err;
    }
    while (s != NULL) {
        /*
         * In the pointer algorithm below:
         * name1=val1;  name2=val2;
         * ^     ^      ^
         * |     |      |
         * s     val    snext
         */
        if ((snext = strchr(s, delim1)) != NULL)
            *(snext++) = '\0';
        if ((val = strchr(s, delim2)) != NULL){
            *(val++) = '\0';
            if (decode){
                if (uri_percent_decode(val, &valu) < 0)
                    goto err;
            }
            else
                if ((valu = strdup(val)) == NULL){
                    clixon_err(OE_UNIX, errno, "strdup");
                    goto err;
                }
            if ((cv = cvec_add(cvv, CGV_STRING)) == NULL){
                clixon_err(OE_UNIX, errno, "cvec_add");
                goto err;
            }
            while ((strlen(s) > 0) && isblank(*s))
                s++;
            cv_name_set(cv, s);
            cv_string_set(cv, valu);
            if (valu) {
                free(valu);
                valu = NULL;
            }
        }
        else{
            if (strlen(s)){
                if ((cv = cvec_add(cvv, CGV_EMPTY)) == NULL){
                    clixon_err(OE_UNIX, errno, "cvec_add");
                    goto err;
                }
                cv_name_set(cv, s);
            }
        }
        s = snext;
    }
    retval = 0;
 done:
    *cvp = cvv;
    if (s0)
        free(s0);
    if (valu)
        free(valu);
    return retval;
 err:
    if (cvv){
        cvec_free(cvv);
        cvv = NULL;
    }
    goto done;
}

/*! Split colon-separated node identifier into prefix and name
 *
 * @param[in]  node-id
 * @param[out] prefix  If non-NULL, return malloced string, or NULL.
 * @param[out] id      If non-NULL, return malloced identifier.
 * @retval     0       OK
 * @retval    -1       Error
 * @code
 *    char      *prefix = NULL;
 *    char      *id = NULL;
 *    if (nodeid_split(nodeid, &prefix, &id) < 0)
 *       goto done;
 *    if (prefix)
 *       free(prefix);
 *    if (id)
 *       free(id);
 * @note caller need to free id and prefix after use
 */
int
nodeid_split(const char *nodeid,
             char      **prefix,
             char      **id)
{
    return clixon_strsplit(nodeid, ':', prefix, id);
}

/*! Trim blanks from front and end of a string, return new string
 *
 * The function modifies the input string
 * The return value is a pointer into the existing string
 * @param[in]  str  May be modified
 * @retval     s    Pointer into existing str after trimming blanks
 * @see clixon_trim2  generic trim characters
 */
char *
clixon_trim(char *str)
{
    char *s = str;
    int   i;

    while (strlen(s) && isblank(s[0])) /* trim from front */
        s++;
    for (i=(int)strlen(s)-1; i>=0; i--){ /* trim from rear */
        if (isblank(s[i]))
            s[i] = '\0';
        else
            break;
    }
    return s;
}

/*! Generic trim chars from front and end of a string destructively
 *
 * The function modifies the input string
 * The return value is a pointer into the existing string
 * @param[in]  str    Input string may be modified
 * @param[in]  trims  Characters to trim: a vector of characters
 * @retval     s      Pointer into existing str after trimming blanks
 */
char *
clixon_trim2(char       *str,
             const char *trims)
{
    char *s = str;
    int   i;

    while (strlen(s) && strchr(trims, s[0])) /* trim from front */
        s++;
    for (i=(int)strlen(s)-1; i>=0; i--){ /* trim from rear */
        if (strchr(trims, s[i]))
            s[i] = '\0';
        else
            break;
    }
    return s;
}

/*! check string equals (NULL is equal) 
 *
 * @param[in]  s1  String 1
 * @param[in]  s2  String 2
 * @retval     0   Equal
 * @retval    <0   s1 is less than s2
 * @retval    >0   s1 is greater than s2
 */
int
clicon_strcmp(const char *s1,
              const char *s2)
{
    if (s1 == NULL && s2 == NULL)
        return 0;
    if (s1 == NULL) /* empty string first */
        return -1;
    if (s2 == NULL)
        return 1;
    return strcmp(s1, s2);
}

/*! Return byte length of the first UTF-8 character in str
 *
 * A well-formed sequence is 1-4 bytes. An invalid or truncated sequence
 * counts as one byte so callers can advance without reading past NUL.
 * @param[in]  str  UTF-8 string, must not be NULL
 * @retval     n    Byte length of the first character, 0 if str is empty
 */
size_t
clixon_utf8_seqlen(const char *str)
{
    const unsigned char *s = (const unsigned char *)str;
    unsigned char        c;

    if (s[0] == '\0')
        return 0;
    c = s[0];
    if (c < 0x80)
        return 1;
    if ((c & 0xe0) == 0xc0){
        if ((s[1] & 0xc0) == 0x80)
            return 2;
        return 1;
    }
    if ((c & 0xf0) == 0xe0){
        if ((s[1] & 0xc0) == 0x80 && (s[2] & 0xc0) == 0x80)
            return 3;
        return 1;
    }
    if ((c & 0xf8) == 0xf0){
        if ((s[1] & 0xc0) == 0x80 && (s[2] & 0xc0) == 0x80 && (s[3] & 0xc0) == 0x80)
            return 4;
        return 1;
    }
    return 1;
}

/*! Return number of UTF-8 characters in str
 *
 * YANG string length and XPath string-length() count Unicode characters,
 * not UTF-8 bytes. ASCII characters are one byte, so the result matches
 * strlen() for ASCII.
 * @param[in]  str  UTF-8 string, or NULL
 * @retval     n    Number of characters
 * @see RFC 7950 Section 9.4.4
 */
size_t
clixon_utf8_strlen(const char *str)
{
    size_t n = 0;
    size_t len;

    if (str == NULL)
        return 0;
    while (*str != '\0'){
        len = clixon_utf8_seqlen(str);
        str += len;
        n++;
    }
    return n;
}

/*! Return byte offset of UTF-8 character index idx
 *
 * @param[in]  str  UTF-8 string, must not be NULL
 * @param[in]  idx  Character index, 0 is the first character
 * @retval     n    Byte offset of that character, or strlen(str) if idx is past the end
 */
size_t
clixon_utf8_offset(const char *str,
                   size_t      idx)
{
    size_t off = 0;
    size_t n = 0;
    size_t len;

    while (str[off] != '\0' && n < idx){
        len = clixon_utf8_seqlen(str + off);
        off += len;
        n++;
    }
    return off;
}

/*! Translate from unicode in hex form to utf-8
 *
 * @param[in]  uc16     Unicode as 2-byte hex int
 * @param[out] utf8str  UTF-8 string
 * @param[out] utflen   Length utf string
 * @retval     0        OK
 * @retval    -1        Error
 */
static int
clixon_unicode2utf8_one(uint16_t uc16,
                        char    *utfstr,
                        size_t   utflen)
{
    int retval = -1;

    if (utflen < 5){
        clixon_err(OE_UNIX, EINVAL, "Length of utfstr is not >=4");
        goto done;
    }
    if (uc16<0x80)
        *utfstr++=uc16;
    else if (uc16<0x800){
        *utfstr++=192+uc16/64;
        *utfstr++=128+uc16%64;
    }
    else if (uc16-0xd800u<0x800){
        clixon_err(OE_UNIX, EINVAL, "unicode2utf error");
        goto done;
    }
    else{
        *utfstr++=224+uc16/4096;
        *utfstr++=128+(uc16/64)%64;
        *utfstr++=128+uc16%64;
    }
    *utfstr++=0;
    retval = 0;
 done:
    return retval;
}

/*! Translate unicode hexstring on the form "ABCD" to UTF-8 in string form
 *
 * @param[in]  ucstr    Unicode as string of 2-byte hex codes
 * @param[out] utfstr   UTF-8 character string must be length >=5
 * @param[out] utflen   Length of utfstr
 * @retval     0        OK
 * @retval    -1        Error
 */
int
clixon_unicode2utf8(const char *ucstr,
                    char       *utfstr,
                    size_t      utflen)
{
    int      retval = -1;
    size_t   len;
    int      i;
    char     c;
    int      j;
    uint16_t uc16 = 0;

    if (ucstr == NULL || utfstr == NULL){
        clixon_err(OE_UNIX, EINVAL, "input param is NULL");
        goto done;
    }
    if ((len = strlen(ucstr)) != 4){
        clixon_err(OE_UNIX, EINVAL, "Length of ucstr is not 4");
        goto done;
    }
    for (i=0; i<len; i++){
         c = ucstr[i]&0xFF;
         if ('0' <= c && c <= '9')
            j = c-'0';
         else if ('A' <= c && c <= 'F')
            j = c+10-'A';
         else if ('a' <= c && c <= 'f')
            j = c+10-'a';
         else{
             clixon_err(OE_UNIX, 0, "no match");
             goto done;
         }
         if (uc16 != 0)
            uc16 <<= 4;
         uc16 |= j;
    }
    if (clixon_unicode2utf8_one(uc16, utfstr, utflen) < 0)
        goto done;
    retval = 0;
 done:
    return retval;
}

/*! Substitute ${var} in string with variables in cvv
 *
 * @param[in]  str  Input string, can be modified
 * @param[in]  cvv  Variable name/value vector
 * @param[out] cb   Result buffer (assumed created on entry)
 * @retval     0    OK
 * @retval    -1    Error
 */
int
clixon_str_subst(char *str,
                 cvec *cvv,
                 cbuf *cb)
{
    int     retval = -1;
    char  **vec = NULL;
    int     nvec = 0;
    int     i;
    cg_var *cv;
    char   *var;
    char   *varname;
    char   *varval;

    if (cb == NULL){
        clixon_err(OE_UNIX, EINVAL, "cb is NULL");
        goto done;
    }
    if (clixon_strsep2(str, "${", "}", &vec, &nvec) < 0)
        goto done;
    if (nvec > 1){
        i = 0;
        while (i < nvec){
            cprintf(cb, "%s", vec[i++]);
            if (i == nvec)
                break;
            var = vec[i++];
            cv = NULL;
            while ((cv = cvec_each(cvv, cv)) != NULL){
                if ((varname = cv_name_get(cv)) == NULL)
                    continue;
                if (strcmp(varname, var) != 0)
                    continue;
                varval = cv_string_get(cv);
                cprintf(cb, "%s", varval?varval:"");
                break;
            }
        }
    }
    else {
        cprintf(cb, "%s", str);
    }
    retval = 0;
 done:
    if (vec)
        free(vec);
    return retval;
}

/*! Prepend a sub-string to start of each line occurrences of a specific character
 *
 * @param[in]  str    Input string
 * @param[in]  substr Prefix string, eg "+  "
 * @param[out] cb     Result buffer (assumed created on entry)
 * @retval     0      OK
 * @retval    -1      Error
 * @code
 *   cbuf *cb = cbuf_new();
 *   if (clixon_str_char_append("a\nb",  "\\n", cb) < 0)
 *      err;
 *   // cbuf_get(cb) is "a\\nb"
 * @endcode
 */
int
clixon_newline_prepend(const char *str,
                       const char *substr,
                       cbuf       *cb)
{
    int         retval = -1;
    const char *s;
    const char  ch = '\n';

    if (str == NULL || substr == NULL || cb == NULL){
        clixon_err(OE_UNIX, EINVAL, "str, substr or cb is NULL");
        goto done;
    }
    cbuf_append_str(cb, substr);
    for (s = str; *s; s++){
        if (*s == ch && strlen(s) > 1){
            cbuf_append(cb, *s);
            cbuf_append_str(cb, substr);
        }
        else
            cbuf_append(cb, *s);
    }
    retval = 0;
 done:
    return retval;
}

/*! Replacer for non-posix memmem() function for binary strstr
 *
 * @param[in]  haystack  Input string
 * @param[in]  hlen      Length of haystack
 * @param[in]  needle    Input string to search for
 * @param[in]  nlen      Length of needle
 * @retval     ptr       Pointer to first occurrence of needle in haystack
 * @retval     NULL      Not found
 */
void *
my_memmem(const void *haystack,
          size_t      hlen,
          const void *needle,
          size_t      nlen)
{
    const unsigned char *h = haystack;
    const unsigned char *n = needle;
    size_t i;

    if (nlen == 0) return (void *)h;
    if (nlen > hlen) return NULL;
    for (i = 0; i <= hlen - nlen; i++)
        if (memcmp(h + i, n, nlen) == 0)
            return (void *)(h + i);
    return NULL;
}

/*! strndup() for systems without it, such as xBSD
 */
#ifndef HAVE_STRNDUP
char *
clicon_strndup(const char *str,
               size_t      len)
{
  char *new;
  size_t slen;

  slen  = strlen(str);
  len = (len < slen ? len : slen);

  new = malloc(len + 1);
  if (new == NULL)
    return NULL;

  new[len] = '\0';
  memcpy(new, str, len);

  return new;
}
#endif /* ! HAVE_STRNDUP */
