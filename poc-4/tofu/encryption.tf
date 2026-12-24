# OpenTofu native state and plan encryption.
# Set TOFU_STATE_PASSPHRASE in your shell before running tofu init/plan/apply.
# Do not commit the passphrase, .terraform/, state files, or saved plans.
#
# Example (Linux/macOS):
#   export TOFU_STATE_PASSPHRASE='use-a-long-unique-local-demo-passphrase'
#
# This file is kept separate to make the encryption configuration easy to find.
terraform {
  encryption {
    key_provider "pbkdf2" "local_state_key" {
      passphrase = env("TOFU_STATE_PASSPHRASE")
    }

    method "aes_gcm" "local_state_method" {
      keys = key_provider.pbkdf2.local_state_key
    }

    state {
      method = method.aes_gcm.local_state_method
    }

    plan {
      method = method.aes_gcm.local_state_method
    }
  }
}
