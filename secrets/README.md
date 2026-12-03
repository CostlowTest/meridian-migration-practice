# Secrets in meridian_payments project (names/types only; values are NEVER exported)
#
# ID: github_packages_pat
# Name: github_packages_pat
# Type: SecretText
# Manager: harnessSecretManager
# Used by: CI pipelines (GitHub Packages Maven auth), modernize pipeline (Maven auth)
#
# ID: github_costlow_test_pat
# Name: github_costlow_test_pat
# Type: SecretText
# Manager: harnessSecretManager
# Used by: modernize pipeline (git push to CostlowTest repos)
#
# ID: moderne_token
# Name: moderne_token
# Type: SecretText
# Manager: harnessSecretManager
# Used by: modernize pipeline (mod config moderne login)
#
# ID: meridian_gh_packages
# Name: GitHub Packages Token
# Type: SecretText
# Manager: harnessSecretManager
# Description: GitHub PAT for publishing Maven artifacts to maven.pkg.github.com
# Used by: Publish pipelines
#
# ID: meridian_registry_pat
# Name: Meridian Artifact Registry PAT
# Type: SecretText
# Manager: harnessSecretManager
# Description: PAT for publishing Maven artifacts to pkg.harness.io
#
# ID: harnessoauthaccesstoken_github_1796227913622
# Name: Harness-Oauth-access-token-...
# Type: SecretText
# Manager: harnessSecretManager
# Used by: connector_Github_2162 (GitHub OAuth authentication)