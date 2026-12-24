# Built-in syntax grammars for cat

Status: 74 grammars, original work; unverified against any reference highlighter. Date: 2026-12-24

## Provenance

Every file in `src/syntax/builtin/` was written for util-core from knowledge of each language's syntax. No text was copied or adapted from bat, Sublime Text packages, TextMate bundles, syntect, GitHub linguist or any other grammar, so no license audit is needed (decision 0001). Each file carries the header `# Original grammar written for util-core (LGPL-2.1-or-later WITH Simple-Library-Usage-exception).` The files use the Sublime syntax format only and run on our own engine (`src/syntax/`, sublime-syntax.md). The grammars are embedded at build time (`src/syntax/builtin.zig`) and loaded after the user's grammars.

## Languages and detection

| Grammar | Extensions (and names) | First line |
|---|---|---|
| asm | asm s S nasm inc | .file/.text/.section/... or NASM `bits`/`section`/`global` |
| batch | bat cmd btm | |
| c | c h | modeline |
| cpp | cpp cc cxx c++ hpp hh hxx h++ ipp tpp inl | modeline |
| css | css pcss | `@charset` |
| diff | diff patch rej | `diff `, `Index:`, `--- `, mail `From <sha>` |
| go | go | `Code generated ... DO NOT EDIT.` |
| html | html htm xhtml shtml xht | doctype, `<html` |
| ini | ini desktop service socket timer mount target path gitconfig editorconfig properties repo inf reg theme directory | |
| java | java jsh | |
| javascript | js mjs cjs jsx es6 | node/deno/bun shebang |
| json | json jsonc json5 geojson webmanifest har ipynb babelrc eslintrc code-workspace | |
| makefile | mk mak make Makefile makefile GNUmakefile BSDmakefile Makefile.am Makefile.in Makefile.inc | |
| markdown | md markdown mkd mkdn mdown mdwn mdx | |
| nim | nim nims nimble | `nim` shebang |
| odin | odin | |
| powershell | ps1 psm1 psd1 ps1xml pssc psrc cdxml | `pwsh` shebang |
| python | py pyw pyi pyx pxd gyp gypi SConstruct SConscript wscript tac | `python` shebang |
| ruby | rb rake gemspec ru rbw builder thor podspec jbuilder; Rakefile Gemfile Guardfile Capfile Vagrantfile Podfile Brewfile Berksfile | `ruby` shebang |
| rust | rs | `rust-script` shebang |
| shell | sh bash zsh ksh dash ash bashrc bash_profile profile zshrc zshenv ... PKGBUILD APKBUILD ebuild | `sh`/`bash`/`zsh`/... shebang |
| sql | sql ddl dml psql pgsql mysql sqlite hql | |
| toml | toml Cargo.lock Pipfile poetry.lock | |
| tsx | tsx (TypeScript with JSX, by `extends`) | |
| typescript | ts mts cts | ts-node/deno/bun shebang |
| yaml | yaml yml clang-format clang-tidy yamllint | `%YAML` |
| zig | zig zon | `zig` shebang |
| conf | conf cfg sshd_config ssh_config sysctl fstab crontab hosts resolv exports limits nanorc htaccess wgetrc curlrc inputrc gemrc npmrc netrc pam rc rules motd | |
| cmake | cmake CMakeLists.txt CMakeCache.txt ctest cpack | |
| csharp | cs csx cake | |
| dockerfile | Dockerfile dockerfile Containerfile containerfile | `# syntax=docker` |
| dotenv | env .env envrc env.example env.local env.development env.production env.test env.sample | |
| gitignore | gitignore gitattributes gitmodules dockerignore npmignore ignore mailmap git-blame-ignore-revs | |
| haskell | hs hsc lhs hs-boot purs | `runhaskell` shebang |
| kotlin | kt kts | |
| lua | lua rockspec luacheckrc | `lua`/`luajit` shebang |
| perl | pl pm pod t psgi cgi perl ph | `perl` shebang |
| php | php phtml php3 php4 php5 phps phpt inc | `<?php`, `php` shebang |
| swift | swift | `swift` shebang |
| vim | vim vimrc gvimrc nvimrc exrc | `" vim:` |
| xml | xml svg xsd xsl xslt xaml axaml csproj vbproj fsproj vcxproj props targets plist rss atom wsdl resx nuspec kml gpx xliff glade ui manifest appxmanifest mobileconfig storyboard xib config | `<?xml` |
| asciidoc | adoc asciidoc asc |  |
| awk | awk gawk | first-line match |
| clojure | clj cljs cljc edn bb | first-line match |
| csv | csv tsv |  |
| dart | dart |  |
| elixir | ex exs eex | first-line match |
| erlang | erl hrl escript rebar.config app.src | first-line match |
| fsharp | fs fsi fsx fsscript |  |
| glsl | glsl vert frag geom tesc tese comp | first-line match |
| graphql | graphql gql graphqls |  |
| groovy | groovy gradle gvy gy Jenkinsfile | first-line match |
| handlebars | hbs handlebars mustache |  |
| hcl | tf tfvars hcl nomad |  |
| hlsl | hlsl hlsli fx fxh cginc compute usf |  |
| jinja | j2 jinja jinja2 twig njk liquid | first-line match |
| julia | jl | first-line match |
| latex | tex latex sty cls bib ltx dtx | first-line match |
| less | less |  |
| meson | meson meson.build meson_options.txt meson.options |  |
| ninja | ninja build.ninja |  |
| nix | nix |  |
| pascal | pas pp dpr lpr |  |
| protobuf | proto |  |
| qmake | pro pri prf prl |  |
| r | r R Rprofile | first-line match |
| rst | rst rest |  |
| sass | sass |  |
| scala | scala sc sbt |  |
| scss | scss |  |
| tcl | tcl tk itcl exp | first-line match |
| vb | vb vbs bas vba frm |  |
| verilog | v vh sv svh |  |
| vhdl | vhd vhdl |  |

`cat --list-languages` prints what is loaded.

## Embedding and closers

- HTML: `<script>` is JavaScript and `<style>` is CSS, up to the closing tag. Attribute values (`style=`, `on...=`) are strings.
- Markdown: a fence naming a language we have (sh, c, c++, python, js, ts, tsx, json, yaml, toml, html, xml, css, rust, go, zig, java, ruby, sql, diff, lua, php, ini, dockerfile, make, cmake, c#, kotlin, swift, perl, powershell, nim, haskell, markdown and their common aliases) is highlighted as it; other fences are one code block. A fence closes only with the characters that opened it.
- Closers must match their opener: shell, Ruby, Perl, PHP and HCL heredocs; C++, Rust, Swift, C#, Lua and R raw and long strings; YAML block scalars (by indentation).
- SQL: a string in Python, JavaScript, TypeScript, Java, Go, Rust, PHP, Ruby or C# that begins like a statement (`SELECT ... FROM`, `INSERT INTO`, `UPDATE x SET`, `DELETE FROM`, `CREATE TABLE`, ...) is highlighted as SQL; a multi-line string may start it on a later line. Interpolation inside such a string (`${x}`) is not highlighted, and Python f-strings are left alone.

## Known limitations (all grammars)

Highlighting reads one line at a time and knows no types, so these stay approximations:

- A JavaScript or TypeScript regex literal is recognised after operators, `(`, `,`, `[` and keywords only; `if (a) /x/.test(s)` reads as division.
- In `.tsx`, `<T>(` opens an element (as TypeScript itself reads it); write `<T,>(`. `.ts` has no JSX.
- User type names are told from variables by capitalisation where the language's convention allows it; in Go, C and others it does not.
- A heredoc body starts on the line after the one that opens it; two on one line are read last first.
- An SQL guess can be wrong for prose that begins like a statement.

## Themes and speed

Markdown, AsciiDoc and reStructuredText bold and italic, and headings, use the terminal's bold and italic (`markup.*` rules of every built-in theme).

Measured 2026-12-24 (ReleaseSafe, one thread, a loaded 12-thread machine): files of 0.4 to 1 MB in Zig, Python, shell, C++, HTML, YAML and Markdown take 0.05 to 0.4 s with 13 to 16 MB max RSS; a one-line file takes 0.02 to 0.05 s, which is mostly parsing the 74 grammars (done in every highlighted run; there is no cache). Lines over 1 MiB are not highlighted.
