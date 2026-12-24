package com.chessbraining.api.auth;

import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.*;
import com.chessbraining.api.common.ApiException;
import com.chessbraining.api.profile.GuestProfileEntity;
import com.chessbraining.api.profile.GuestProfileRepository;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.*;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/auth")
public class AuthController {
    private final AccountRepository accounts;
    private final GuestProfileRepository profiles;
    private final PasswordEncoder passwords;
    private final JwtEncoder encoder;
    private final GoogleIdentity google;
    private final String dummyHash;

    AuthController(AccountRepository accounts, GuestProfileRepository profiles,
                   PasswordEncoder passwords, JwtEncoder encoder, GoogleIdentity google) {
        this.accounts = accounts;
        this.profiles = profiles;
        this.passwords = passwords;
        this.encoder = encoder;
        this.google = google;
        this.dummyHash = passwords.encode(UUID.randomUUID().toString());
    }

    record Credentials(String email, String password, String playerName) {}
    record GoogleRequest(String credential) {}
    record Identity(String playerId, String playerName, String email) {}
    record Session(String token, Instant expiresAt, Identity user) {}

    @GetMapping("/config")
    public Map<String, String> config() {
        return Map.of("googleClientId", google.clientId());
    }

    @GetMapping("/me")
    public Identity me(@AuthenticationPrincipal Jwt jwt) {
        if (jwt == null) throw unauthorized();
        return identity(accounts.findById(jwt.getSubject()).orElseThrow(this::unauthorized));
    }

    @PostMapping("/register")
    @Transactional
    public Session register(@RequestBody Credentials form) {
        String email = email(form.email());
        if (form.password() == null || form.password().length() < 12 || form.password().length() > 128)
            throw invalid("Use a password between 12 and 128 characters.");
        String name = form.playerName() == null ? "" : form.playerName().strip();
        if (name.isEmpty() || name.length() > 32) throw invalid("Enter a player name up to 32 characters.");
        return create(new Account(email, passwords.encode(form.password()), null), name);
    }

    @PostMapping("/login")
    public Session login(@RequestBody Credentials form) {
        if (form.password() == null || form.password().length() > 128) throw unauthorized();
        var account = accounts.findByEmail(email(form.email())).orElse(null);
        String hash = account == null ? null : account.passwordHash;
        if (!passwords.matches(form.password(), hash == null ? dummyHash : hash) || hash == null)
            throw unauthorized();
        return session(account);
    }

    @PostMapping("/google")
    @Transactional
    public Session google(@RequestBody GoogleRequest form) {
        Jwt verified = google.verify(form.credential());
        var existing = accounts.findByGoogleSubject(verified.getSubject());
        if (existing.isPresent()) return session(existing.get());
        String name = verified.getClaimAsString("name");
        if (name == null || name.isBlank() || name.length() > 32) name = "Player";
        // A matching email alone must never attach Google to a password account.
        return create(new Account(email(verified.getClaimAsString("email")), null, verified.getSubject()), name);
    }

    private Session create(Account account, String name) {
        if (accounts.findByEmail(account.email).isPresent()) throw conflict();
        try {
            accounts.saveAndFlush(account);
        } catch (DataIntegrityViolationException ex) {
            throw conflict();
        }
        var profile = new GuestProfileEntity();
        profile.setPlayerId(account.id);
        profile.setPlayerName(name);
        profiles.save(profile);
        return session(account);
    }

    private Identity identity(Account account) {
        String name = profiles.findById(account.id).map(GuestProfileEntity::getPlayerName).orElse("Player");
        return new Identity(account.id, name, account.email);
    }

    private Session session(Account account) {
        Instant now = Instant.now().truncatedTo(ChronoUnit.SECONDS);
        Instant expires = now.plus(2, ChronoUnit.HOURS);
        var claims = JwtClaimsSet.builder().issuer(TokenConfig.ISSUER).subject(account.id)
                .audience(List.of(TokenConfig.AUDIENCE)).issuedAt(now).expiresAt(expires)
                .id(UUID.randomUUID().toString()).build();
        var header = JwsHeader.with(MacAlgorithm.HS256).build();
        var jwt = encoder.encode(JwtEncoderParameters.from(header, claims));
        return new Session(jwt.getTokenValue(), expires, identity(account));
    }

    private String email(String value) {
        String email = value == null ? "" : value.strip().toLowerCase(Locale.ROOT);
        if (email.length() > 254 || !email.matches("[^\\s@]+@[^\\s@]+\\.[^\\s@]+"))
            throw invalid("Enter a valid email address.");
        return email;
    }

    private ApiException invalid(String message) {
        return new ApiException(HttpStatus.BAD_REQUEST, "INVALID_INPUT", message);
    }

    private ApiException unauthorized() {
        return new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_LOGIN", "Incorrect email or password.");
    }

    private ApiException conflict() {
        return new ApiException(HttpStatus.CONFLICT, "ACCOUNT_EXISTS", "This email is in use. Sign in using your original method.");
    }
}
