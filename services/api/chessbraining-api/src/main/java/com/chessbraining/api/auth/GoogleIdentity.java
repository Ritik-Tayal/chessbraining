package com.chessbraining.api.auth;

import com.chessbraining.api.common.ApiException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.security.oauth2.jwt.*;
import org.springframework.stereotype.Component;

@Component
class GoogleIdentity {
    private final String clientId;
    private final JwtDecoder decoder;

    @org.springframework.beans.factory.annotation.Autowired
    GoogleIdentity(@Value("${GOOGLE_CLIENT_ID:}") String clientId) {
        this(clientId, NimbusJwtDecoder.withJwkSetUri("https://www.googleapis.com/oauth2/v3/certs").build());
    }

    GoogleIdentity(String clientId, JwtDecoder decoder) {
        this.clientId = clientId;
        this.decoder = decoder;
    }

    String clientId() { return clientId; }

    Jwt verify(String credential) {
        if (clientId.isBlank()) throw new ApiException(HttpStatus.SERVICE_UNAVAILABLE,
                "GOOGLE_DISABLED", "Google sign-in is not configured.");
        try {
            if (credential != null && !credential.isBlank() && credential.length() <= 8192) {
                Jwt token = decoder.decode(credential);
                String issuer = token.getClaimAsString("iss");
                if (("https://accounts.google.com".equals(issuer) || "accounts.google.com".equals(issuer))
                        && token.getAudience() != null && token.getAudience().contains(clientId)
                        && token.getExpiresAt() != null && token.getSubject() != null && !token.getSubject().isBlank()
                        && Boolean.TRUE.equals(token.getClaim("email_verified"))) return token;
            }
        } catch (JwtException | IllegalArgumentException ignored) {
            // Avoid returning provider diagnostics or credentials.
        }
        throw new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_GOOGLE_TOKEN", "Google sign-in failed.");
    }
}
