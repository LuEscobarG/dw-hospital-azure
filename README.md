# Data warehouse hospitalario en Azure

`Terraform/` contiene la infraestructura de Azure SQL Database y Azure Data Factory. Los archivos `1_bronze.sql`, `2_silver.sql` y `3_gold.sql` definen las capas del almacén. Los scripts del 4 al 7 cargan datos ficticios de clase. `arm_template.zip` contiene las plantillas ARM de Data Factory.

Para desplegar el proyecto se requiere Terraform 1.5 o posterior, Azure CLI, PowerShell y `sqlcmd`. Inicia sesión con `az login`, configura la variable de entorno `TF_VAR_sql_admin_password` y ejecuta `terraform init` y `terraform plan` desde `Terraform/`. Revisa el plan antes de ejecutar `terraform apply`.

La carga inicial crea las tablas y carga los datos de ejemplo. Volver a ejecutar la carga elimina y recrea las tablas.
