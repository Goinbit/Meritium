# 05 Build, Release & Ops

## Purpose
Provide build/release reproducibility inputs and operational controls relevant to audit and launch readiness.

## Populate with
- [ ] Build/toolchain requirements and commands (Linux x86_64, Rust/C++/Foundry/CMake/Boost versions)
- [ ] Binary/image/contract artifact hashes and provenance
- [ ] CI/RC workflow snapshots (`.github/workflows/ci.yml`, `release-candidate.yml`) and gate results
- [ ] Deployment evidence with verified chain/network/tx proof (exclude local-suspected records from production claims)
- [ ] Observability/alert setup: OTLP/collector/prometheus mapping, rule validation, dashboard/notification evidence (`deploy/prometheus-rules/*`, `deploy/OBSERVABILITY_NOTES.md`)
- [ ] Key management, access control, incident/rollback runbooks and drill records
- [ ] Open risks/blockers and approved waivers

## References
- `deploy/scripts/{protocol-check.sh,release-readiness-snapshot.sh,emit-release-metadata.sh,check-release-metadata.sh}`
- `deploy/deployments/README.md`
