#!/bin/bash
# Modal invokes the image ENTRYPOINT with its runner args — the worker
# image's own entrypoint would ignore them, so exec through.
exec "$@"
