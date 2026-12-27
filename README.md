# libeo

The shared library behind the Elanthia Online e-scripts for Lich 5
(GemStone IV). It holds what the scripts have in common: sending commands
and reading the answers, hands and containers, looting, the bank and shops,
herbs, the Adventurer's Guild, casting, and settings. Each script keeps only
its own settings, command line and flow.

The library needs Lich 5.22.0 or later. A script may need a newer one, and
says which in its header: the scripts whose setup is a WebUI window (eloot,
ebounty, ewaggle, eherbs, ecleanse) ask for Lich 5.28.0.

**API docs:** https://elanthia-online.github.io/libeo/

## For players

A script that needs libeo and does not find it says so, with the command
below. On Lich 5.25.0 or later, add it once:

```
;lich5-update --add-gem=elanthia-online/libeo
```

Lich installs the latest release, and a newer one when you log in after it
comes out. `;lich5-update --gems` lists what is installed;
`;lich5-update --update-gem=elanthia-online/libeo` updates now, and
`;lich5-update --remove-gem=elanthia-online/libeo` stops following it.

On an older Lich, download `libeo-<version>.gem` from the
[releases](https://github.com/elanthia-online/libeo/releases) and run:

```
gem install ./libeo-<version>.gem
libeo install            # copies libeo.lic and eo/ into Lich's scripts/
libeo doctor             # what is installed and whether it is intact
libeo uninstall
```

The installer finds Lich from `--lich-dir PATH`, the `LICH_DIR` environment
variable, or the usual install places. Either way, an upgrade removes the
files a newer version no longer has.

## For script authors

```ruby
Script.loadlib('libeo')
Script.run('libeo') if Gem::Version.new(::EO::VERSION) < Gem::Version.new('0.65.17')
EO.require('0.65.17')
```

`Script.loadlib` loads libeo once a session and never again, so the second
line runs it when the session's copy is older than the script was built
against: that is what picks up a libeo updated while Lich was running.
`EO.require` then stops the script with a clear message when the installed
libeo is still older, or too new for it. The scripts here also say how to
add libeo when `Script.loadlib` does not find it; copy that from any of
them. The library is `scripts/eo/`, one file per
subject, each opening with what it holds; the API docs have every module
and method.

Game rules and parsing belong in Lich, and are called directly. libeo holds
the glue the scripts share.

## The scripts in this repository

- `scripts/eloot.lic`
- `scripts/ebounty.lic`
- `scripts/echild.lic`
- `scripts/escortgo2.lic`
- `scripts/ewaggle.lic`
- `scripts/ecleanse.lic`
- `scripts/eherbs.lic`
- `scripts/ewander.lic`

Each is as it stands on the library. Where one behaves differently from its
copy in `elanthia-online/scripts`, it is listed in
[docs/behaviour-changes.md](docs/behaviour-changes.md).

### Trying them during the beta

The gem installs the library only. Until these versions replace the ones in
`elanthia-online/scripts`, get a script by hand:

1. Add libeo as above.
2. Download the script from `scripts/` here and save it in Lich's
   `scripts/custom/` folder (make the folder if it is not there).
3. Run it as usual, `;eloot`. Lich says `custom/eloot active` when it is the
   copy from `custom/` that started.

It goes in `custom/` and not in `scripts/` because Lich's updater keeps
`scripts/` in step with `elanthia-online/scripts`: at the next login it would
put the released version back over a copy saved there, `ewaggle.lic` for
everyone and any other script you track. Lich never writes to `custom/`, and
runs a script from there ahead of one of the same name in `scripts/`.

A copy in `custom/` does not update itself; download it again for a newer
one. To go back to the released script, delete the copy.

## Developing

```
bundle install
bundle exec rspec        # nothing needs a running Lich
COVERAGE=1 bundle exec rspec
bundle exec rubocop
bundle exec rake doc     # the API docs, into doc/
bundle exec rake gem     # dist/libeo-<version>.gem
```

The library's specs stand in for Lich's globals with small fakes. A
script's methods are read out of its `.lic` with Prism
(`spec/lic_source.rb`) and run the same way. `spec/fixtures/game/` holds
real game lines for the patterns to be checked against.

A change a script depends on bumps `EO::VERSION` and the script's own
version. A tag `v<version>` builds the gem and attaches it to a GitHub
release; the docs are published from `main`.
