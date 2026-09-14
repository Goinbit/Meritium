# H-03 amd64 Build Reliability Runbook

## Scope
Eliminate Apple Silicon QEMU build instability by moving release builds to native `x86_64` Docker Buildx hosts.

## Current State (2026-06-13)
- Historical blocker: local macOS arm64 cross-build (`linux/amd64`) had long stalls/retries.
- Previous dedicated/native build hosts are not currently available for new work.
- `47.239.143.161` has expired and must not be used for SSH/buildx attempts.
- The user reports only one server remains. Treat that server as production/runtime capacity, not as a heavy build host.
- Next required action: provision a replacement native `x86_64` Linux builder, then run the preflight below before any Meritium build.

## Replacement Builder Minimum
- Architecture: native `x86_64` / `amd64`, not ARM with QEMU.
- CPU: minimum 8 cores; recommended 16 cores.
- Memory: minimum 16 GiB; recommended 32 GiB.
- Disk: minimum 150 GiB SSD; recommended 200 GiB SSD.
- Runtime: Docker + Docker Buildx.
- Workload isolation: do not co-locate business containers or the only production validator on this builder.

## Required Artifacts
- Build helper: `deploy/scripts/buildx-build.sh`
- Readiness checker: `deploy/scripts/check-amd64-builder-readiness.sh`

## Preflight
From local workspace:

```bash
cd /Users/macos/Desktop/Claude/Meritium
SSH_PASSWORD='***' \
TARGET_HOSTS=<new-builder-ip> \
RUN_REMOTE_SMOKE=1 \
./deploy/scripts/check-amd64-builder-readiness.sh
```

Expected:
- host arch is `x86_64`
- `docker` + `buildx` available
- `linux/amd64` smoke build passes

## Build Execution (native amd64 host)
Use the replacement builder and run build in its repo copy:

```bash
ssh root@<new-builder-ip> \
  'cd /root/Meritium && ./deploy/scripts/buildx-build.sh runtime mainnet-rc'
```

Optional push (registry tag required):

```bash
ssh root@<new-builder-ip> \
  'cd /root/Meritium && PUSH=1 IMAGE_NAME=<registry>/meritium-node ./deploy/scripts/buildx-build.sh runtime v1.0.0'
```

## Acceptance
1. `check-amd64-builder-readiness.sh` returns `FAIL=0`.
2. Target image build completes on native amd64 host without QEMU fallback.
3. Build logs show no builder bootstrapping loop on arm64 emulation path.

## Rollback
If remote build host is unavailable:
1. Do not run heavy buildx work on the only remaining production/runtime server.
2. Use local `buildx-build.sh` with retries only for intermediate diagnostics, not release proof.
3. Set `BUILDER=default` and `DOCKER_CONTEXT=default` for local diagnostics.
4. Reduce risk by building intermediate targets first (`cpp-builder`, `rust-builder`) to isolate failures.
