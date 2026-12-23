# Contributing clixon code

The clixon project welcomes contributions from the community.

Contributions are best done posting issues and pull requests. Discussions are welcome on the Matrix clixon forum https://matrix.to/#/#clixonforum:matrix.org.

* [Licensing](#licensing)
* [C style](#c-style)
* [Pull requests](#pull-requests)
* [Testing](#testing)
* [Optimization](#optimization)
* [How to document the code](#how-to-document-the-code)

## Licensing

A contribution must follow the [CLIXON licensing](https://github.com/clicon/clixon/blob/master/LICENSE.md)
with the dual licensing: either Apache License, Version 2.0 or
GNU General Public License Version 3.

Note especially, the contribution license agreement (CLA) is described in the CLA section of the Apache License, Version 2.0.

## Pull requests

Things to think about (some may not be applicable)

* If there is an associated issue, link to it
* Add a line in CHANGELOG.md
* Extend or add a regression test.
* Modify the clixon-docs (separate PR/repo)

## Priority

Contributions are welcome but reviews and merges are prioritized as follows:

1. Vulnerabily reports (please see SECURITY.md)
2. Critical bugs that cause crash, locking, non-compliance, especially in backend code
3. Other bugs that cause regression failures, eg in client code
4. Performance
5. New features in core clixon (lib/backend): please motivate
6. New features in example or cli support/common code, eg show commands: please motivate and consider plugin/downstream?

Sponsoring is welcome to motivate increased priority

## Testing

For a new feature, write (or extend) [a clixon test](https://github.com/clicon/clixon/blob/master/test/README.md), including functionality and negative tests. Tests are then run automatically as regression on commit [by github actions](https://github.com/clicon/clixon/actions/).

The tests use shell scripts, with some "expect" sh macros. Use a "new" command for each sub-test, since they delimit tests for usage in valgrind/mem tests.

These tests are also the basis for more extensive CI tests run by the project which
include:
- [Memory tests](https://github.com/clicon/clixon/tree/master/test#memory-leak-test), using Valgrind. Running the .mem.sh for cli, backend,netconf and restconf is mandatory.
- [Vagrant tests on other operating systems](https://github.com/clicon/clixon/tree/master/test/vagrant). Other OS:s include ubuntu, centos and freebsd
- [Coverage tests](https://app.codecov.io/gh/clicon/clixon)
- [Fuzzing](https://github.com/clicon/clixon/tree/master/fuzz) Fuzzing are run occasionally using AFL
- [Static analysis] See below

## C style

Clixon uses 4-char space indentation.

### Function declarations

Functions in C code are written as follows:
```
static int
myfn(int           par1,
     my_structure *par2)
{
    int           retval = -1;
    my_structure *ms;

    ms = NULL;
```
Notes:
1. The return type of the function and all qualifers on first line (`static int`)
2. Function name and first parameter on second line, thereafter each parameter on own line
3. Each parameter indented to match the "longest" (`my_structure`)
4. Pointer declarations written: `type *p`, not: `type* p`.
5. All local variables in a function declared at top of function, not inline with C-statements.
6. Local variables can be initialized with scalars or constants, not eg malloc or functions with return values that need to be  checked for errors
7. There is a single empty line between local variable declarations and the first function statement.

Function signatures are declared in include files or in forward declaration using "one-line" syntax, unless very long:
```
static int myfn(int par1, my_structure *par2);
```

### Conditional blocks

Boolean conditions are written as:
```
    if (xe->x_next + 1 < 0){
        x = 0;
    }
    else {
        x = 1;
    }
```

Notes:
1. Spaces between operand and operators
2. If comparing a more complex expression or function call with a simple value, the value comes after the expression
3. The else is on a separate row (not: "} else {"

It is not necessary to have full brackets for single line, ie the following is OK (but be careful):
```
    if (x - 1 < 0)
        x = 0;
    else
        x = 1;
```

### Errors

Error handling follows the "fail early and loud" principle. That is, unless a specific error-handling
is identified, exit as soon as possible and with an explicit error log.

Errors are typically declared as follows:
```
    if (myfn(0) < 0){
       clixon_err(OE_UNIX, EINVAL, "myfn");
       goto done;
    }
```

All function returns that have return values must be checked

Default return values form a function are:
- `0`  OK
- `-1` Fatal Error

In some cases, Clixon uses three-value returns as follows:
- `1`  OK
- `0`  Invalid
- `-1` Fatal error

### Return values and goto:s

Clixon uses goto:s only to get a single point of exit functions as follows:
```
{
    int retval = -1;

    ...
    retval = 0;
  done:
    return retval
}
```

Notes:
1. Use only a single return statement in a function
2. Do not use goto:s in other ways

### Comments

Use `/* */`. Use `//` only for temporary comments.

Do not use "======", ">>>>>" or "<<<<<<" in comments since git merge conflict uses that.

### Format ints

Use:

- %zu for size_t
- PRIu64 for uint64
- %p for pointers

### Banned functions

Clixon enforces a list of banned unsafe C functions at compile time via `lib/clixon/banned.h`, which is included after all other includes in every `.c`, `.y`, and `.l` file (and by extension in generated `.tab.c` and `lex.*.c` files). Using any of these functions causes a compile error:

| Banned     | Safe alternative                              |
|------------|-----------------------------------------------|
| `strcpy`   | `memcpy` (when length is known)               |
| `strcat`   | `snprintf` or explicit `memcpy`               |
| `sprintf`  | `snprintf`                                    |
| `vsprintf` | `vsnprintf`                                   |
| `gets`     | `fgets`                                       |
| `system`   | `fork` + `execv` (see `clixon_proc.c`)        |

### Include files

Avoid include statements in .h files, place them in .c files whenever possible.

The reason is to avoid deep include chains where file dependencies are
difficult to analyze and understand. If include statements are only placed in .c
files, there is only a single level of include file dependencies.

The drawback is that the same include file may need to be repeated in many .c files.

### Structs

Struct fields should have a prefix to distinguish them from other struct fields. The prefix should use an abbreviation of the struct name.

Example:
```
  struct my_struct{
    int   ms_foo;
    char *ms_string[42];
  }
```
where `ms_` is the prefix and is an abbreviation of `my_struct`.

### Global variables

Try to avoid global variables.

If you absolutely need a global variable, try to contain it as static within a
single C-file, ie do not declare it extern and do not use it in other files.

Also, always prepend a global variable with `_`, underscore.

## Static analysis

You can run Clang's static analyzer locally with
[`scan-build`](https://clang-analyzer.llvm.org/scan-build.html). It
intercepts the normal build, so it still produces a working build in
addition to an analysis report:

```
scan-build ./configure --enable-debug CC=clang
scan-build make -C lib    # or any other subdirectory, or the whole tree
```

This prints any findings directly, and also writes an HTML report.

Coverity is run regularly on the repo as well.

## Optimization

Optimizating Clixon code is based on observable improvement of measurements of cycles or memory usage.

Usually, new clixon code starts out with functional compliance
with appropriate regression tests.

Therafter "non-functional" analysis, including performance tests can
be made. Performance improvements should be based on specific usecase
and actual measurement. The benefit of an optimization should
be larger than a potential increase of complexity.

## How to document the code

```
/*! This is a small comment on one line
 *
 * This is a detailed description
 * spanning several lines.
 *
 * Example usage:
 * @code
 *   fn(a, &b);
 * @endcode
 *
 * @param[in]     src     This is a description of the first parameter
 * @param[in,out] dest    This is a description of the second parameter
 * @retval        0       This is a description of the return value
 * @retval       -1       This is a description of another return value
 * @see                   See also this function
 */
```
