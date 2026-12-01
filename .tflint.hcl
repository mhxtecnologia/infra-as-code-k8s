# tflint: lint dos módulos e stacks, incluindo a análise das chamadas de
# módulos locais.
config {
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "all"
  version = "0.17.0"
  source  = "github.com/terraform-linters/tflint-ruleset-terraform"
}
