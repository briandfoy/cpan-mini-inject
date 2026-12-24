# CPAN::Mini::Inject

Adds your own distributions to a local CPAN::Mini mirror. Shawn Sorichetti
wrote it; brian d foy maintains it now. This file is in the repo but is not
distributed (see `MANIFEST.SKIP`).

## Layout

* `lib/CPAN/Mini/Inject.pm` is the main module, a subclass of CPAN::Mini.
  The distribution `$VERSION` is here.
* `lib/CPAN/Mini/Inject/Config.pm` reads the `key: value` config file. It has
  its own `$VERSION`, and so does `bin/mcpani`.
* `bin/mcpani` is the command-line tool.
* `Makefile.PL` is a modulino. Run it to build, or `require` it and call
  `arguments` to get the `WriteMakefile` data.
* `t/lib/Local/` has test helpers, including a small local web server.
* `t/html/` is what that server serves. `t/local/mymodules/` has
  distributions to inject.
* `MANIFEST` lists the files in the distribution. Add new files to it.
* The GitHub workflows come from https://github.com/briandfoy/github_workflows.

## Terms

* `remote` is the CPAN site to mirror from.
* `local` is the MiniCPAN that clients install from.
* `repository` holds your distributions and the `modulelist` file until
  `inject` copies them into `local`.

## Perl and tests

* The minimum Perl is v5.16, because of CPAN::Checksums.
* `prove -l t` runs the tests. So do `perl Makefile.PL` and `make test`.
* Tests that use the local server are skipped without HTTP::Daemon and
  Net::EmptyPort. `t/exceptions.t` is skipped without Test::Exception.
* `t/testremote.t` and `t/exceptions.t` look up host names that should not
  exist.
* Root ignores file modes, so tests for unwritable files must skip for root.

## Behavior to keep

* The `CPAN::Meta::Converter::_clean_version` override in `Inject.pm` keeps
  version strings such as `v1.0.0_02` as they were declared (GitHub #11).
* An injected module replaces the CPAN entry in `02packages.details.txt.gz`,
  even when CPAN has a higher version.
* Versions found in the distribution win over the `version` given to `add`.
* A missing `02packages.details.txt.gz` is a warning, not an error, so you
  can inject into an empty directory (GitHub #9).
