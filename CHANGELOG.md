# Changelog

## 3.5.2-10

Seerr 3.5.2 ([upstream release notes](https://github.com/seerr-team/seerr/releases/tag/v3.5.2)).

### Fixes

- The setting "Desktop icon opens" is removed, it had no effect on FygoOS 1.2.1202: the desktop icon always opens the FygoOS window. With External access on, the address with the port still opens in a browser. ([5929705](https://github.com/ValentinDoche/jellyseer-fygoos/commit/5929705))
- An update no longer turns External access off: the settings stay as they were. ([bf97284](https://github.com/ValentinDoche/jellyseer-fygoos/commit/bf97284))

## 3.5.2-9

Seerr 3.5.2 ([upstream release notes](https://github.com/seerr-team/seerr/releases/tag/v3.5.2)).

### Features

- While Seerr is not answering yet, the waiting page reloads by itself every 5 seconds in a browser, no need to reload it by hand. ([bcc658e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/bcc658e), [3ab9bd8](https://github.com/ValentinDoche/jellyseer-fygoos/commit/3ab9bd8))

### Core

- Shared gateway gateway-fygoos v1.3.0. ([bcc658e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/bcc658e))

## 3.5.2-8

Seerr 3.5.2 ([upstream release notes](https://github.com/seerr-team/seerr/releases/tag/v3.5.2)).

### Fixes

- When its shared folder is missing, Seerr no longer starts on an empty database: an error message says what to check. ([4a52ea7](https://github.com/ValentinDoche/jellyseer-fygoos/commit/4a52ea7), [24c206f](https://github.com/ValentinDoche/jellyseer-fygoos/commit/24c206f), [a0fac29](https://github.com/ValentinDoche/jellyseer-fygoos/commit/a0fac29))
- A shared folder path ending with a slash is recognized. ([24c206f](https://github.com/ValentinDoche/jellyseer-fygoos/commit/24c206f))

### CI/CD

- The Debian 12 image of the integration test is pinned by digest, the same for every release until it is refreshed by hand. ([215ad9c](https://github.com/ValentinDoche/jellyseer-fygoos/commit/215ad9c))

## 3.5.2-7

Seerr 3.5.2 ([upstream release notes](https://github.com/seerr-team/seerr/releases/tag/v3.5.2)).

### Core

- Security update of the shared gateway: gateway-fygoos v1.2.1. ([78b8442](https://github.com/ValentinDoche/jellyseer-fygoos/commit/78b8442))

## 3.5.2-6

Seerr 3.5.2 ([upstream release notes](https://github.com/seerr-team/seerr/releases/tag/v3.5.2)).

### Fixes

- A click on a push notification opens the movie, the series or the issue in Seerr, instead of a FygoOS address. ([12f326e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/12f326e))
- `/app/seerr/api-docs` opens the API documentation, instead of redirecting outside Seerr. ([b3dbbdf](https://github.com/ValentinDoche/jellyseer-fygoos/commit/b3dbbdf))

### CI/CD

- The integration test runs on Debian 12, the system of FygoOS, on x86-64 and ARM64. ([effc40d](https://github.com/ValentinDoche/jellyseer-fygoos/commit/effc40d), [5b8b505](https://github.com/ValentinDoche/jellyseer-fygoos/commit/5b8b505))

## 3.5.2-5

Seerr 3.5.2 ([upstream release notes](https://github.com/seerr-team/seerr/releases/tag/v3.5.2)).

### Features

- Clearer install form: the port comes first, each field is explained, with a reminder to set up Seerr before turning on External access. ([d6a70af](https://github.com/ValentinDoche/jellyseer-fygoos/commit/d6a70af))
- Clearer settings: example addresses, and a note that a new browser tab needs External access. ([fb12452](https://github.com/ValentinDoche/jellyseer-fygoos/commit/fb12452))

### Fixes

- A long start (database update, slow NAS) no longer ends in an error: a waiting message is shown until Seerr answers. ([a2aa82e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/a2aa82e))
- Stop and start work after an update even if the previous version is still running. ([1e8994e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/1e8994e))
- When port 45055, which Seerr needs internally, is already used, the error message says what to do. ([1e8994e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/1e8994e))
- The chosen port is kept when the settings are saved without it, instead of going back to 5055. ([9383a38](https://github.com/ValentinDoche/jellyseer-fygoos/commit/9383a38))
- The waiting message says what to do if Seerr still does not answer. ([4481ae7](https://github.com/ValentinDoche/jellyseer-fygoos/commit/4481ae7))
- Startup and gateway logs of more than 5 MB are cut when Seerr starts. ([7f1c652](https://github.com/ValentinDoche/jellyseer-fygoos/commit/7f1c652))
- Uninstalling with "Delete it" also deletes the data when its folder is reached through a link. ([5308c9e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/5308c9e))
- Uninstalling with "Delete it" never empties a folder that is not Seerr's, and reports what was not deleted. ([5308c9e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/5308c9e))
- The uninstall form says that "Delete it" empties the whole Seerr shared folder, including files you added. ([d89b1a2](https://github.com/ValentinDoche/jellyseer-fygoos/commit/d89b1a2))

### Core

- Shared gateway gateway-fygoos v1.2.0. ([6918a4e](https://github.com/ValentinDoche/jellyseer-fygoos/commit/6918a4e))

### CI/CD

- The push of the README screenshots is tried again when it fails, and a failure of the screenshots alone has its own issue title. ([ea56218](https://github.com/ValentinDoche/jellyseer-fygoos/commit/ea56218))
- An issue is opened when the update check fails. ([8db7486](https://github.com/ValentinDoche/jellyseer-fygoos/commit/8db7486))
- The SHA-256 checksums of Node.js are pinned in the build. ([d6d9e0c](https://github.com/ValentinDoche/jellyseer-fygoos/commit/d6d9e0c))
- The build refuses native files that need a newer libstdc++ than the one of Debian 12. ([65a7293](https://github.com/ValentinDoche/jellyseer-fygoos/commit/65a7293), [bb6f775](https://github.com/ValentinDoche/jellyseer-fygoos/commit/bb6f775))
- The FygoOS test and the gateway updates come from the shared repository ci-fygoos. ([117246d](https://github.com/ValentinDoche/jellyseer-fygoos/commit/117246d))

## 3.5.2-4

Seerr 3.5.2 ([upstream release notes](https://github.com/seerr-team/seerr/releases/tag/v3.5.2)).

### Features

- Seerr in a FygoOS window, one package for ARM64 and x86-64. ([19d3d55](https://github.com/ValentinDoche/jellyseer-fygoos/commit/19d3d55))
- Port for the other apps on the NAS, optional External access. ([19d3d55](https://github.com/ValentinDoche/jellyseer-fygoos/commit/19d3d55))

### Fixes

- Seerr starts on FygoOS: its SQLite module needed newer system libraries. ([6ebed1a](https://github.com/ValentinDoche/jellyseer-fygoos/commit/6ebed1a))
- Installation on FygoOS 1.2.1010, which refused the package. ([cc8ae77](https://github.com/ValentinDoche/jellyseer-fygoos/commit/cc8ae77))
- External access is shown as off in the install form when it is off. ([cc8ae77](https://github.com/ValentinDoche/jellyseer-fygoos/commit/cc8ae77))
- Pages load correctly in the FygoOS window. ([928c1be](https://github.com/ValentinDoche/jellyseer-fygoos/commit/928c1be))
