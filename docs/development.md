# Developing eider-sql

`sh scripts/test.sh` (an installed Eider 0.7.6 or later is enough; `EIDER_TOOLCHAIN=...` names an eider-lang checkout for unreleased work, which `ASAN=1` also needs). The checker, parser, generator, builder and compile-time tests need nothing else; the server tests (the corpus against Describe, generated code, migrations and runners racing on the lock) start PostgreSQL in podman (`scripts/pg-up.sh`, port 55440, skipped with a message without podman). `sh scripts/regen-out.sh` rewrites the expected outputs; `sh scripts/version.sh` checks the version files.
