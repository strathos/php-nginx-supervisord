# Alpine + php-fpm + nginx + supervisord

This image is based on Alpine Linux and bundles php-fpm, Nginx and Supervisord
in a one image.

## Why?

As php applications usually run a separate php-fpm and a web server, it's hard
to include static files to a build. I know this is against container philosophy
to have multiple applications in a single container, but with php there really
isn't a good way to handle this.

This image is mainly intended for Drupal and the included packages are according
to their documentation.

## How?

The configuration is based on how Wodby does things. That's why the source code
should be in a directory called src and it should be mounted/copied to
/var/www/html/web inside the container.

User inside the container is www-data with UID and GID of 1000 by default. These
can be changed with environment variables PUID and PGID.

Nginx is listening on 8080 and running as www-data (non-root).

Nginx and php-fpm are connected via Unix socket (unix:/run/php-fpm.sock) instead
of TCP socket. However as the parent Dockerfile exposes the port 9000, it will
be listed as exposed even though nothing is listening on it.

Included tools are Composer and the runner for Drush.

Example docker-compose.yml file for development work:

```yaml
services:
  app:
    image: strathos/php-nginx-supervisord:latest
    container_name: app
    #environment:
    #  PUID: 1001
    #  PGID: 1001
    ports:
      - 8080:8080
    volumes:
      - ./src:/var/www/html/web
```

## Image build

The `extensions` stage compiles PHP extensions. The final `runtime` stage starts
from the same pinned PHP base and installs the runtime packages, then
copies only extension binaries and their ini files from the builder. Compilers,
development headers, and PECL build artifacts stay in the builder. Runtime tools
such as Git, Composer, and image utilities remain available.

The runtime stage checks that all required extensions load, so a missing shared
library fails the build on either target architecture. When adding an
extension, add its runtime libraries to the runtime package list and
include the module in the loading check.

## Dependency updates

The Dockerfile pins the PHP and Composer images by version and multi-platform
digest and pins PECL releases. Renovate tracks those inputs and GitHub Actions.

BuildKit selects `packages/<TARGETARCH>/build.lock` and `runtime.lock`.
Each line pins one direct dependency as `name=version-rN`. Keep package names
in sync across both architectures. Renovate checks the x86_64 and aarch64
indexes separately and groups APK updates in one PR. Versions can differ.

If Alpine retires a pin, builds fail until the affected lock files are updated.
Refresh the Renovate PR and verify both builds. Transitive dependencies are
resolved by APK. Use the published image digest to retrieve an exact build.

Pull requests to main, image-related pushes to main and manual runs build and
test on native amd64 and arm64 runners. Each build checks both Alpine package
lists against the current repositories, validates PHP extensions, Nginx,
PHP-FPM and Composer, then checks HTTP health and PHP execution.

Only pushes and manual runs on main publish the tested images to Docker Hub.
The multi-platform tags are `latest` and `sha-<seven-character commit ID>`.
The individual images use the same commit tag with `-amd64` or `-arm64` appended.

Run the amd64 checks locally without publishing or using the GitHub cache:

```sh
act pull_request -j build --matrix arch:amd64 -P ubuntu-26.04=catthehacker/ubuntu:act-26.04
```

For arm64, use `--matrix arch:arm64` and map `ubuntu-26.04-arm` to the runner
image. Cross-architecture builds require local emulation.

Allowed PHP, Alpine, and Composer versions are defined in `renovate.json` and
the Dockerfile. Some upgrade paths are restricted for compatibility; versions
outside those limits require updating the configuration before Renovate can
propose them.

When upgrading Alpine, update the PHP image tag, its allowed tag pattern and
both APK registry branches in `renovate.json`, then refresh all four locks.
