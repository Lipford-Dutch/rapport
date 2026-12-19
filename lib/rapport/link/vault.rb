module Rapport
  module Link
    # Encrypts the Link credentials Rapport must present or use (the peer's
    # token and signing secrets) with a key derived from SECRET_KEY_BASE
    # (SPEC §2.4). A value that no longer decrypts, as after restoring onto an
    # install with another SECRET_KEY_BASE, reads as nil: pair again.
    module Vault
      PURPOSE = "rapport link/v1 credentials".freeze

      module_function

      def encrypt(value)
        return nil if value.blank?

        encryptor.encrypt_and_sign(value.to_s)
      end

      def decrypt(ciphertext)
        return nil if ciphertext.blank?

        encryptor.decrypt_and_verify(ciphertext)
      rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature
        nil
      end

      def encryptor
        cipher = "aes-256-gcm"
        key = Rails.application.key_generator.generate_key(PURPOSE, ActiveSupport::MessageEncryptor.key_len(cipher))
        ActiveSupport::MessageEncryptor.new(key, cipher: cipher)
      end
    end
  end
end
