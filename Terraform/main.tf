terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.100"
    }
  }
}

# Autenticación con la sesión activa de Azure CLI.
provider "azurerm" {
  features {}
}

variable "sql_admin_password" {
  type      = string
  sensitive = true
}

locals {
  # Incrementar únicamente para recargar el hospital. Los scripts eliminan tablas.
  dw_seed_version = "1"

  dw_sql_scripts = [
    "1_bronze.sql",
    "2_silver.sql",
    "3_gold.sql",
    "4_insert_bronze_patients.sql",
    "5_insert_bronze_admissions.sql",
    "6_insert_bronze_diagnoses.sql",
    "7_insert_bronze_billing.sql",
  ]
}

# 1. El grupo original se conserva porque Terraform ya lo administra.
resource "azurerm_resource_group" "rg" {
  name     = "gr-ucb-hospital"
  location = "brazilsouth"
}

# Grupo nuevo para los recursos del examen.
resource "azurerm_resource_group" "hospital" {
  name     = "azurerm_resource_group.rg.9205814.13377806"
  location = "westus"
}

# 2. Servidor Azure SQL en West US.
resource "azurerm_mssql_server" "sql_server" {
  name                         = "sql-ucb-server-hospital-9205814-13377806"
  resource_group_name          = azurerm_resource_group.hospital.name
  location                     = "westus"
  version                      = "12.0"
  administrator_login          = "LuciaGherald"
  administrator_login_password = var.sql_admin_password
  minimum_tls_version          = "1.2"

}

# Regla para la IPv4 pública del equipo que ejecuta sqlcmd.
resource "azurerm_mssql_firewall_rule" "allow_azure_services" {
  name             = "AllowAllWindowsAzureIps"
  server_id        = azurerm_mssql_server.sql_server.id
  start_ip_address = "177.222.50.105"
  end_ip_address   = "177.222.50.105"
}

# Habilita explicitamente la conexion desde servicios alojados en Azure.
resource "azurerm_mssql_firewall_rule" "allow_azure_services_explicit" {
  name             = "AllowAzureServices"
  server_id        = azurerm_mssql_server.sql_server.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

resource "azurerm_mssql_database" "db" {
  for_each = toset(["dw_hospital"])

  name                        = each.value
  server_id                   = azurerm_mssql_server.sql_server.id
  collation                   = "SQL_Latin1_General_CP1_CI_AS"
  sku_name                    = "GP_S_Gen5_1"
  max_size_gb                 = 32
  min_capacity                = 0.5
  auto_pause_delay_in_minutes = 60
}

# 3. Creación de las tablas y carga inicial de Bronze.
# El primer script elimina tablas existentes. Para repetir la carga, incrementar
# dw_seed_version conscientemente antes de ejecutar terraform apply.
resource "terraform_data" "dw_schema" {
  triggers_replace = [
    azurerm_mssql_database.db["dw_hospital"].id,
    local.dw_seed_version,
  ]

  depends_on = [
    azurerm_mssql_firewall_rule.allow_azure_services,
  ]

  lifecycle {
    precondition {
      condition     = alltrue([for script in local.dw_sql_scripts : fileexists("${path.module}/sql/${script}")])
      error_message = "Deben existir los siete scripts SQL de carga DW en sql/."
    }
  }

  provisioner "local-exec" {
    interpreter = ["PowerShell", "-NoProfile", "-NonInteractive", "-Command"]

    environment = {
      SQL_SERVER      = azurerm_mssql_server.sql_server.fully_qualified_domain_name
      SQL_DATABASE    = azurerm_mssql_database.db["dw_hospital"].name
      SQL_USER        = azurerm_mssql_server.sql_server.administrator_login
      SQLCMDPASSWORD  = azurerm_mssql_server.sql_server.administrator_login_password
      SQL_SCRIPT_DIR  = abspath("${path.module}/sql")
      SQL_SCRIPT_LIST = join(";", local.dw_sql_scripts)
    }

    command = <<-POWERSHELL
      $ErrorActionPreference = "Stop"
      $sqlcmdCommand = Get-Command sqlcmd -ErrorAction SilentlyContinue | Select-Object -First 1
      $sqlcmd = if ($sqlcmdCommand) { $sqlcmdCommand.Source } elseif (Test-Path -LiteralPath "C:\Program Files\SqlCmd\sqlcmd.exe") { "C:\Program Files\SqlCmd\sqlcmd.exe" } else { throw "Instale sqlcmd antes de ejecutar Terraform." }
      $commonArgs = @("-S", $env:SQL_SERVER, "-d", $env:SQL_DATABASE, "-U", $env:SQL_USER, "-b", "-r", "1", "-l", "30")

      $connected = $false
      for ($attempt = 1; $attempt -le 12; $attempt++) {
        & $sqlcmd @commonArgs -Q "SET NOCOUNT ON; SELECT 1;" *> $null
        if ($LASTEXITCODE -eq 0) {
          $connected = $true
          break
        }
        Start-Sleep -Seconds 10
      }
      if (-not $connected) {
        throw "No se pudo conectar a la base DW despues de crearla y configurar el firewall."
      }

      foreach ($scriptName in $env:SQL_SCRIPT_LIST.Split(";")) {
        $scriptPath = Join-Path $env:SQL_SCRIPT_DIR $scriptName
        if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
          throw "No existe el script SQL: $scriptPath"
        }
        Write-Host "Ejecutando $scriptName en $env:SQL_DATABASE"
        & $sqlcmd @commonArgs -i $scriptPath
        if ($LASTEXITCODE -ne 0) {
          throw "Fallo $scriptName (codigo $LASTEXITCODE)."
        }
      }
    POWERSHELL
  }
}

# 4. Data Factory en West US.
resource "azurerm_data_factory" "adf" {
  name                = "adf-ucb-transporte-us-9205814-13377806"
  resource_group_name = azurerm_resource_group.hospital.name
  location            = "westus"
}
