# wmanager remote

wmanager's fork of [RustDesk](https://github.com/rustdesk/rustdesk): remote support and remote work for computers
managed by [wmanager](https://github.com/lechup/wmanager). Its design is wmanager's
[docs/v2.md](https://github.com/lechup/wmanager/blob/main/docs/v2.md).

**This is not RustDesk.** RustDesk's name and logo are its authors'; this fork is neither made nor endorsed by them.
For RustDesk itself, its issues and its releases, go to [rustdesk/rustdesk](https://github.com/rustdesk/rustdesk).
Builds of this fork will carry wmanager's names, not RustDesk's.

## What it will be

- **`wmanager-remote`**, on the computer: a service next to wmanager's agent, on Windows and on Linux. It registers
  with wmanager's server by a signed request, and admits only sessions signed in `wmanager-sign`, with a password
  the agent sets for each session.
- **`wmanager-viewer`**, for the technician and for the person working remotely, on Windows and on Linux.

RustDesk's client and the protocol between the two ends stay as they are (video and its codecs, input, clipboard,
file transfer, sound, several screens). Cut: discovery in the local network, direct and hole-punched connections,
RustDesk's own accounts and address book, the web client, plugins. Replaced: the registration with the ID server and
a session's admission. The ID server and the relay are not here: they are written in Go in `wmanager-server`, on
RustDesk's protocol definitions.

## Where it stands

RustDesk 1.5.3, with this README, and RustDesk's GitHub workflows, funding and issue templates removed (they build
and publish RustDesk's own releases and point to RustDesk's channels). Nothing in the code is changed yet. The first
step is a trial: both parts built reproducibly in wmanager's release image.

## Following RustDesk

- **`wmanager`**, the default branch: a RustDesk release and our changes on top of it. `git diff <tag> wmanager`
  (for the RustDesk tag last merged) shows all of them.
- **Each RustDesk release is merged into `wmanager`** within two weeks of it, at once when it fixes a security issue.
  It is merged, never rebased: wmanager's release build pins a commit of this branch, and that commit must stay.
- A merge that brings back RustDesk's workflows removes them again.
- `libs/hbb_common` (RustDesk's protocol definitions and common code) stays RustDesk's own repository until a change
  needs it.

```sh
git remote add upstream https://github.com/rustdesk/rustdesk.git
git fetch upstream tag <tag>
git merge <tag>
git submodule update --init
```

## License

[AGPL-3.0](../LICENCE), as RustDesk. wmanager itself is GPL v3; its server's ID server and relay take RustDesk's
protocol definitions, so AGPL's terms reach that server too, and its source is public in wmanager's repository.
