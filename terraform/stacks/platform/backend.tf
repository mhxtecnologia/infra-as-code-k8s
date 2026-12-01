terraform {
  # Estado remoto no PostgreSQL (backend "pg"): um schema por stack e
  # lock por advisory lock. A conexão vem de PG_CONN_STR, nunca do código.
  backend "pg" {
    schema_name = "platform"
  }
}
