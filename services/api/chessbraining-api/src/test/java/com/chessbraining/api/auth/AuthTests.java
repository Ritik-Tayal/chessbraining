package com.chessbraining.api.auth;

import java.time.Instant;
import java.util.*;
import com.chessbraining.api.common.ApiException;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import tools.jackson.databind.ObjectMapper;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties = "GOOGLE_CLIENT_ID=")
@ActiveProfiles("test")
@AutoConfigureMockMvc
class AuthTests {
    @Autowired MockMvc mvc;
    @Autowired AccountRepository accounts;
    @Autowired AuthController auth;
    @Autowired ObjectMapper json;
    @Autowired com.chessbraining.api.profile.GuestProfileRepository profiles;
    @Autowired org.springframework.security.crypto.password.PasswordEncoder passwords;
    @Autowired org.springframework.security.oauth2.jwt.JwtEncoder encoder;
    @Autowired org.springframework.security.oauth2.jwt.JwtDecoder decoder;

    @Test void googleUsesSubjectAndCannotClaimAnExistingPasswordAccount() {
        var provider = new GoogleIdentity("web-client", token -> Jwt.withTokenValue(token)
                .header("alg","RS256").subject(token.equals("collision") ? "other-sub" : "stable-sub")
                .issuer("https://accounts.google.com").expiresAt(Instant.now().plusSeconds(60))
                .audience(List.of("web-client")).claim("email_verified", true)
                .claim("email", token + "@example.org").claim("name", "Bishop").build());
        var controller = new AuthController(accounts, profiles, passwords, encoder, provider);
        var first = controller.google(new AuthController.GoogleRequest("first"));
        var again = controller.google(new AuthController.GoogleRequest("changed"));
        assertEquals(first.user().playerId(), again.user().playerId());
        assertEquals(first.user().playerId(), decoder.decode(first.token()).getSubject());
        assertNull(accounts.findById(first.user().playerId()).orElseThrow().passwordHash);
        auth.register(new AuthController.Credentials("collision@example.org","a-test-password","Other"));
        var denied = assertThrows(ApiException.class,
                () -> controller.google(new AuthController.GoogleRequest("collision")));
        assertEquals(409, denied.getStatus().value());
    }

    @Test void accountIdentityIsProtectedAcrossMatchesAndProfiles() throws Exception {
        String credentials = """
            {"playerName":"Knight","email":"Knight@example.org","password":"only-a-test-password"}
            """;
        String result = mvc.perform(post("/api/v1/auth/register").contentType("application/json").content(credentials))
                .andExpect(status().isOk()).andExpect(jsonPath("$.user.email").value("knight@example.org"))
                .andReturn().getResponse().getContentAsString();
        var body = json.readTree(result);
        String id = body.at("/user/playerId").asString();
        String bearer = "Bearer " + body.get("token").asString();
        assertNotEquals("only-a-test-password", accounts.findById(id).orElseThrow().passwordHash);
        mvc.perform(post("/api/v1/auth/register").contentType("application/json").content(credentials))
                .andExpect(status().isConflict());
        mvc.perform(post("/api/v1/auth/login").contentType("application/json")
                .content(credentials.replace("only-a-test-password", "wrong"))).andExpect(status().isUnauthorized());
        mvc.perform(post("/api/v1/auth/login").contentType("application/json").content(credentials))
                .andExpect(status().isOk()).andExpect(jsonPath("$.user.playerId").value(id));
        mvc.perform(get("/api/v1/auth/me")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/auth/me").header("Authorization", bearer + "x")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/auth/me").header("Authorization", bearer))
                .andExpect(status().isOk()).andExpect(jsonPath("$.playerName").value("Knight"));
        mvc.perform(delete("/api/v1/players/" + id + "/profile")).andExpect(status().isUnauthorized());
        String payload = json.writeValueAsString(Map.of("playerId",id,"playerName","Knight"));
        for (String uri : List.of("/matches","/brain-matches","/matches/x/resign","/brain-matches/x/piece-switch/ready")) {
            String command = uri.endsWith("/ready")
                    ? json.writeValueAsString(Map.of("playerId", id, "finished", false)) : payload;
            mvc.perform(post("/api/v1" + uri).contentType("application/json").content(command))
                    .andExpect(status().isUnauthorized());
        }
        mvc.perform(post("/api/v1/matches").contentType("application/json").content(payload)
                .header("Authorization",bearer)).andExpect(status().isOk());
        var other = auth.register(new AuthController.Credentials("other@example.org","another-test-password","Other"));
        mvc.perform(post("/api/v1/matches").contentType("application/json").content(payload)
                .header("Authorization","Bearer " + other.token())).andExpect(status().isForbidden());
        mvc.perform(put("/api/v1/players/" + id + "/profile").contentType("application/json")
                .content(payload).header("Authorization","Bearer " + other.token())).andExpect(status().isForbidden());
    }

    @Test void disabledGoogleDoesNotAcceptCredentials() throws Exception {
        mvc.perform(post("/api/v1/auth/google").contentType("application/json").content("{}"))
                .andExpect(status().isServiceUnavailable());
    }

    @Test void googleClaimsMustMatchTheConfiguredApplication() {
        GoogleIdentity provider = new GoogleIdentity("web-client", token -> Jwt.withTokenValue(token)
                .header("alg","RS256").subject("google-user").expiresAt(Instant.now().plusSeconds(60))
                .issuer(token.equals("issuer") ? "https://example.org" : "https://accounts.google.com")
                .audience(List.of(token.equals("audience") ? "other" : "web-client"))
                .claim("email_verified", !token.equals("unverified")).build());
        assertEquals("google-user",provider.verify("valid").getSubject());
        for (String token : List.of("issuer","audience","unverified"))
            assertThrows(ApiException.class, () -> provider.verify(token));
    }
}
