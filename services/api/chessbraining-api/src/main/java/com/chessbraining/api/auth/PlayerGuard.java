package com.chessbraining.api.auth;

import java.lang.reflect.Type;
import java.util.Map;
import com.chessbraining.api.common.ApiException;
import com.chessbraining.api.match.PlayerCommand;
import org.springframework.core.MethodParameter;
import org.springframework.http.HttpInputMessage;
import org.springframework.http.HttpStatus;
import org.springframework.http.converter.HttpMessageConverter;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.servlet.mvc.method.annotation.RequestBodyAdviceAdapter;

@ControllerAdvice(basePackages = "com.chessbraining.api.match")
public class PlayerGuard extends RequestBodyAdviceAdapter {
    public static void check(String id) {
        var auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth instanceof JwtAuthenticationToken jwt) {
            if (!jwt.getName().equals(id)) {
                throw new ApiException(HttpStatus.FORBIDDEN, "PLAYER_MISMATCH", "Use your own player ID.");
            }
        } else if (id != null && id.trim().startsWith("acct_")) {
            throw new ApiException(HttpStatus.UNAUTHORIZED, "SIGN_IN_REQUIRED", "Sign in to use this account.");
        }
    }

    @Override
    public boolean supports(MethodParameter parameter, Type type, Class<? extends HttpMessageConverter<?>> converter) {
        return true;
    }

    @Override
    public Object afterBodyRead(Object body, HttpInputMessage input, MethodParameter parameter,
                                Type type, Class<? extends HttpMessageConverter<?>> converter) {
        if (body instanceof PlayerCommand command) check(command.playerId());
        // Resignation and chess rematch endpoints accept maps.
        if (body instanceof Map<?, ?> map && map.get("playerId") instanceof String id) check(id);
        return body;
    }
}
