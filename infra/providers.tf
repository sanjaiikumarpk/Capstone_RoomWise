terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  subscription_id     = "44d80e79-9051-4a78-b819-ed7e1db15997"
  storage_use_azuread = true

  features {}
}
