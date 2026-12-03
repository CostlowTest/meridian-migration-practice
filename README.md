# Harness Export — meridian_payments (default org)

Exported 2026-12-03. Account: ODHUT94IQ6Ky5kohqwLVMQ. Org: default. Project: meridian_payments.

## Pipelines (16 total)

### CI (11 pipelines) — Maven Verify JDK 8 on main, green
Each watches a CostlowTest/meridian-* repo. All 11 are identical in structure — single CI stage, maven:3.8.6-jdk-8 image, Maven settings with github_packages_pat secret for GitHub Packages auth.

| File | Identifier | Repo |
|------|-----------|------|
| ci_meridian_common.yaml | ci_meridian_common | CostlowTest/meridian-common |
| ci_meridian_customer_service.yaml | ci_meridian_customer_service | CostlowTest/meridian-customer-service |
| ci_meridian_fraud_detection_service.yaml | ci_meridian_fraud_detection_service | CostlowTest/meridian-fraud-detection-service |
| ci_meridian_inventory_service.yaml | ci_meridian_inventory_service | CostlowTest/meridian-inventory-service |
| ci_meridian_kyc_service.yaml | ci_meridian_kyc_service | CostlowTest/meridian-kyc-service |
| ci_meridian_notification_service.yaml | ci_meridian_notification_service | CostlowTest/meridian-notification-service |
| ci_meridian_order.yaml | ci_meridian_order | CostlowTest/meridian-order-service |
| ci_meridian_product_service.yaml | ci_meridian_product_service | CostlowTest/meridian-product-service |
| ci_meridian_rest_client.yaml | ci_meridian_rest_client | CostlowTest/meridian-rest-client |
| ci_meridian_risk_score_service.yaml | ci_meridian_risk_score_service | CostlowTest/meridian-risk-score-service |
| ci_meridian_security.yaml | ci_meridian_security | CostlowTest/meridian-security |

### Publish (4 pipelines) — deploy 1.0.0 to GitHub Packages
All use JDK 8, mvn deploy to https://maven.pkg.github.com/CostlowTest/meridian-migration-practice.

| File | Identifier | Repo | Artifact |
|------|-----------|------|----------|
| pub_meridian_common.yaml | pub_meridian_common | meridian-common | whole repo |
| pub_meridian_order_service.yaml | pub_meridian_order_service | meridian-order-service | order-api module |
| pub_meridian_rest_client.yaml | pub_meridian_rest_client | meridian-rest-client | whole repo |
| pub_meridian_security.yaml | pub_meridian_security | meridian-security | whole repo |

### Modernize (1 pipeline)
| File | Identifier | Description |
|------|-----------|-------------|
| modernize.yaml | modernize | Full modernize pipeline: checkout → before scan → SB 2.7 baseline → Java 17 → Spring Boot 3.5 → ecom-libs 2.0.0 → build libs → patch vulns → after scan → report → push branches |

Uses Harness Cloud Cache Intelligence (key: meridian-modernize-m2-moderne-v1, paths: /meridian/home/.m2, /meridian/home/.moderne).
Branch input: auto (modernize/boot3-run-N) or keep/boot3-YYYYMMDD. Never overwrites existing branches.

## Templates (2)

| File | Identifier | Type | Version | Description |
|------|-----------|------|---------|-------------|
| moderne_run_recipe.yaml | moderne_run_recipe | StepGroup (CI) | 1 | mod build, mod run (RECIPE input), jar-safe git apply via apply_last_run.sh |
| moderne_vuln_scan.yaml | moderne_vuln_scan | StepGroup (CI) | 1 | mod build, DependencyVulnerabilityCheck, CSV export, output variables (CVES, FINDINGS) |

## Connectors (1 project + 4 account)

### Project scope
| File | Identifier | Type | Auth |
|------|-----------|------|------|
| connector_Github_2162.yaml | connector_Github_2162 | Github | OAuth (tokenRef: harnessoauthaccesstoken_github_1796227913622) |

### Account scope (referenced by harnessSecretManager in project)
- AWS (account-level AWS connector)
- harnessImage (Harness container image registry)
- harnessLlm (Harness LLM connector)
- harnessSecretManager (Harness built-in secret manager)

## Secrets (6, names/types only — values never exported)

| Identifier | Name | Type | Used by |
|-----------|------|------|---------|
| github_packages_pat | github_packages_pat | SecretText | CI + modernize (GitHub Packages Maven auth) |
| github_costlow_test_pat | github_costlow_test_pat | SecretText | modernize (git push) |
| moderne_token | moderne_token | SecretText | modernize (mod config moderne login) |
| meridian_gh_packages | GitHub Packages Token | SecretText | Publish pipelines |
| meridian_registry_pat | Meridian Artifact Registry PAT | SecretText | Harness AR |
| harnessoauthaccesstoken_github_1796227913622 | Harness-Oauth-access-token-... | SecretText | connector_Github_2162 OAuth |