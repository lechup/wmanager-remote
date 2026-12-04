# wmanager remote

wmanager's fork of [RustDesk](https://github.com/rustdesk/rustdesk): remote support and remote work for computers
managed by [wmanager](https://github.com/lechup/wmanager). Its design is wmanager's
[docs/v2.md](https://github.com/lechup/wmanager/blob/main/docs/v2.md).

**This is not RustDesk.** RustDesk's name and logo are its authors'; this fork is not affiliated with, maintained or
endorsed by them. For RustDesk itself, its issues and its releases, go to
[rustdesk/rustdesk](https://github.com/rustdesk/rustdesk). Builds of this fork will carry wmanager's names, not
RustDesk's.

## What it will be

- **`wmanager-remote`**, on the computer: a service next to wmanager's agent, on Windows and on Linux. It registers
  with wmanager's server by a signed request. For remote support it admits only a session signed in `wmanager-sign`,
  with a password the agent sets for that session; for remote work, only the person the signed state names, after a
  second factor the computer checks itself.
- **`wmanager-viewer`**, for the technician and for the person working remotely, on Windows and on Linux.

RustDesk's client and the protocol between the two ends stay as they are (video and its codecs, input, clipboard,
file transfer, sound, several screens). Cut: discovery in the local network, direct and hole-punched connections,
RustDesk's own accounts and address book, the web client, plugins. Replaced: the registration with the ID server and
a session's admission. The ID server and the relay won't be here: they will be written in Go in `wmanager-server`,
using RustDesk's protocol definitions.

## Where it stands

RustDesk 1.5.3, with this README added, and removed: RustDesk's GitHub workflows, funding file and issue templates,
and its security policy, contributing guides and codes of conduct (they build and publish RustDesk's own releases and
send people to RustDesk's channels). Nothing in the code is changed yet. The first step is a trial: both parts built
reproducibly in wmanager's release image. The toolchain RustDesk builds 1.5.3 with (Rust, Flutter, vcpkg, LLVM, the
Android NDK) and its Windows and Linux build steps are in its removed workflow:
`git show 1.5.3:.github/workflows/flutter-build.yml`. `.github/patches` stays, as that build applies it.

## Following RustDesk

- **`wmanager`**, the default branch: a RustDesk release and our changes on top of it. `git diff <tag> wmanager`
  (for the RustDesk tag last merged) shows all of them.
- **Each RustDesk release is merged into `wmanager`** within two weeks of it, at once when it fixes a security issue.
  It is merged, never rebased: wmanager's release build pins a commit of this branch, and that commit must stay.
- A merge removes again what RustDesk adds or changes under `.github` (other than `patches` and `scripts`), and its
  security policy, contributing guides and codes of conduct in `docs` (in every language).
- `libs/hbb_common` (RustDesk's common code and `rendezvous.proto`; `message.proto` is in `libs/base`) remains a
  submodule of RustDesk's own repository until we need to change it.

```sh
git remote add upstream https://github.com/rustdesk/rustdesk.git
git fetch upstream tag <tag>
git merge <tag>
git rm -r -f -q --ignore-unmatch .github/workflows .github/actions .github/requirements .github/ISSUE_TEMPLATE \
    .github/FUNDING.yml .github/pull_request_template.md docs/SECURITY.md 'docs/CONTRIBUTING*.md' \
    'docs/CODE_OF_CONDUCT*.md'
git commit
git submodule update --init
```

## Security

Report a vulnerability privately, as [SECURITY.md](SECURITY.md) says; not in a public issue.

## License

[AGPL-3.0](../LICENCE), like RustDesk. wmanager itself is GPL v3; `wmanager-server`'s ID server and relay will use
RustDesk's protocol definitions, so AGPL's terms will reach that server too, and its source is public in wmanager's
repository.
