# Data warehouse hospitalario en Azure

`Terraform/` contiene la infraestructura de Azure SQL Database y Azure Data Factory. Los archivos `1_bronze.sql`, `2_silver.sql` y `3_gold.sql` definen las capas del almacén. `arm_template.zip` contiene las plantillas ARM de Data Factory.

Terraform requiere Azure CLI, PowerShell y `sqlcmd`. Para ejecutar la carga inicial, copia los archivos locales `4_insert_bronze_patients.sql`, `5_insert_bronze_admissions.sql`, `6_insert_bronze_diagnoses.sql` y `7_insert_bronze_billing.sql` a `Terraform/sql/`. Proporciona la contraseña de SQL mediante la variable de entorno `TF_VAR_sql_admin_password` y ejecuta Terraform desde `Terraform/`.
