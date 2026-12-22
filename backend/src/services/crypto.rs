use std::fmt;

use aes_gcm::{
    aead::{Aead, KeyInit},
    Aes256Gcm, Key, Nonce,
};
use base64::{
    engine::general_purpose::{STANDARD as BASE64_STD, URL_SAFE_NO_PAD},
    Engine as _,
};
use rand::{rngs::OsRng, RngCore};
use sha2::{Digest, Sha256};

use crate::error::{AppError, AppResult};

const CIPHERTEXT_PREFIX: &str = "v1:";
const NONCE_LEN: usize = 12;
const GCM_TAG_LEN: usize = 16;
const PKCE_VERIFIER_BYTES: usize = 48;

/// AES-256-GCM symmetric cipher for encrypting OAuth tokens, client secrets,
/// and ephemeral PKCE verifiers at rest.
///
/// Ciphertext format: `v1:<base64(nonce[12] || ciphertext_with_tag)>`.
#[derive(Clone)]
pub struct TokenCipher {
    cipher: Aes256Gcm,
}

impl fmt::Debug for TokenCipher {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("TokenCipher([REDACTED])")
    }
}

impl TokenCipher {
    pub fn new(key: [u8; 32]) -> Self {
        let key = Key::<Aes256Gcm>::from_slice(&key);
        Self {
            cipher: Aes256Gcm::new(key),
        }
    }

    /// Encrypts `plaintext` with a fresh random 12-byte nonce and returns `v1:<base64>`.
    pub fn encrypt(&self, plaintext: &str) -> AppResult<String> {
        let mut nonce_bytes = [0u8; NONCE_LEN];
        OsRng.fill_bytes(&mut nonce_bytes);
        let nonce = Nonce::from_slice(&nonce_bytes);

        let ciphertext = self
            .cipher
            .encrypt(nonce, plaintext.as_bytes())
            .map_err(|_| AppError::Internal("failed to encrypt sensitive value".to_string()))?;

        let mut combined = Vec::with_capacity(NONCE_LEN + ciphertext.len());
        combined.extend_from_slice(&nonce_bytes);
        combined.extend_from_slice(&ciphertext);

        Ok(format!(
            "{CIPHERTEXT_PREFIX}{}",
            BASE64_STD.encode(combined)
        ))
    }

    /// Decrypts a `v1:<base64>` ciphertext produced by [`TokenCipher::encrypt`].
    pub fn decrypt(&self, encoded: &str) -> AppResult<String> {
        let payload = encoded.strip_prefix(CIPHERTEXT_PREFIX).ok_or_else(|| {
            AppError::Internal("unsupported encrypted payload format".to_string())
        })?;

        let combined = BASE64_STD
            .decode(payload)
            .map_err(|_| AppError::Internal("invalid encrypted payload encoding".to_string()))?;

        if combined.len() < NONCE_LEN + GCM_TAG_LEN {
            return Err(AppError::Internal(
                "encrypted payload is truncated".to_string(),
            ));
        }

        let (nonce_bytes, ciphertext) = combined.split_at(NONCE_LEN);
        let nonce = Nonce::from_slice(nonce_bytes);

        let plaintext = self
            .cipher
            .decrypt(nonce, ciphertext)
            .map_err(|_| AppError::Internal("failed to decrypt sensitive value".to_string()))?;

        String::from_utf8(plaintext)
            .map_err(|_| AppError::Internal("decrypted payload is not valid UTF-8".to_string()))
    }
}

/// Returns the lowercase hexadecimal SHA-256 digest of `input`.
pub fn sha256_hex(input: &str) -> String {
    let digest = Sha256::digest(input.as_bytes());
    hex::encode(digest)
}

/// Generates a cryptographically random token encoded as unpadded base64url.
pub fn generate_random_token(bytes: usize) -> String {
    let mut buf = vec![0u8; bytes];
    OsRng.fill_bytes(&mut buf);
    URL_SAFE_NO_PAD.encode(buf)
}

/// Generates an RFC 7636 PKCE `(code_verifier, code_challenge)` pair using S256.
pub fn generate_pkce_pair() -> (String, String) {
    let verifier = generate_random_token(PKCE_VERIFIER_BYTES);
    let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
    (verifier, challenge)
}
