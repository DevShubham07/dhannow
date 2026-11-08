package com.navix.config;

import com.navix.common.security.JwtService;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpStatus;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.HttpStatusEntryPoint;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;

/**
 * Real auth (P6): a stateless JWT chain. {@link JwtAuthFilter} validates the bearer
 * token and populates both the {@code ActorContext} (services authorise via
 * {@code requireRole} + the SoD event-trail replay — unchanged) and the Spring
 * {@code SecurityContext}. Authentication is required for all business endpoints;
 * fine-grained role/SoD authorisation stays in the services, so the borrower and
 * staff namespaces (which share {@code /api/applications}) are kept apart by the
 * token's role rather than by URL.
 *
 * <p>The two exceptions are {@code /api/staff/**} and {@code /api/admin/**}, which ARE
 * gated by URL — on {@code ROLE_STAFF}, the token's audience claim promoted to an
 * authority by {@link JwtAuthFilter}. Service-level {@code requireRole} guards assumed
 * that boundary existed; before this matcher, nothing enforced it, and a borrower token
 * reached any staff route whose service lacked its own check.
 *
 * <p>Open (no token): {@code /api/auth/**} (login), the public marketing contact form
 * ({@code /api/contact}), actuator and the API docs. The generic storage presign routes
 * ({@code /api/storage/**}) used to be open too (plan decision 6); that handed any anonymous caller a
 * download URL for any document key, so they now need a token like every other business route, and
 * {@code StorageController} narrows each one to its real callers.
 */
@Configuration
@EnableWebSecurity
public class SecurityConfig {

    /** BCrypt for staff passwords (AuthController login + invite-accept). */
    @Bean
    public PasswordEncoder passwordEncoder() {
        return new BCryptPasswordEncoder();
    }

    @Bean
    public SecurityFilterChain filterChain(HttpSecurity http, JwtService jwtService,
            StaffSessionRegistry staffSessionRegistry, PiiAccessLog piiAccessLog,
            @org.springframework.beans.factory.annotation.Value("${NAVIX_ENV:dev}") String env) throws Exception {
        // PLAN Phase 9: no "Act as role" in prod; the staff console hides the switcher there too.
        boolean actingRoleAllowed = !"prod".equalsIgnoreCase(env);
        http
            .csrf(csrf -> csrf.disable())
            // PLAN Phase 8: the origin allowlist from WebConfig's CorsConfigurationSource; preflights skip the auth gate.
            .cors(org.springframework.security.config.Customizer.withDefaults())
            .sessionManagement(sm -> sm.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(auth -> auth
                    .requestMatchers(
                            "/api/auth/**",
                            "/api/contact",
                            // PLAN Phase 8: the app reads minVersion, flags and contacts before anyone signs in.
                            "/api/app/config",
                            // Provider callbacks carry no user session; each one authenticates itself
                            // against its own shared secret inside the handler.
                            "/api/webhooks/**",
                            // Test server only: exists when NAVIX_STORAGE_LOCAL_DIR is set; the URL's signature is the permission.
                            "/api/test-files/**",
                            "/actuator/**",
                            "/swagger-ui/**", "/swagger-ui.html",
                            "/v3/api-docs/**", "/v3/api-docs").permitAll()
                    // Staff-only namespaces, gated on the token's AUDIENCE (granted as ROLE_STAFF by
                    // JwtAuthFilter) rather than on the 9 individual staff roles — so a tenth role
                    // needs no edit here. Both path forms are listed on purpose: the bare path is a
                    // runtime-only footgun otherwise. Services keep their own requireRole/SoD checks;
                    // this is the namespace boundary those checks assumed but nothing enforced.
                    // /api/collections is here for the same reason: it carries borrower name, masked
                    // PAN, employer and salary for the whole live book, and was reachable by ANY
                    // authenticated token — a borrower's own JWT included — because it fell through
                    // to anyRequest().authenticated(). The audience gate stops that; DSA still
                    // satisfies ROLE_STAFF, so the service rejects that role explicitly.
                    // /api/dashboard is company-wide aggregate counts, staff-only.
                    .requestMatchers("/api/staff", "/api/staff/**", "/api/admin/**", "/api/dsa/**",
                            "/api/collections", "/api/collections/**",
                            "/api/dashboard", "/api/dashboard/**",
                            // The Mandates & debits console; the service narrows it to COLLECTION_HEAD/ADMIN.
                            "/api/mandates", "/api/mandates/**").hasRole("STAFF")
                    .anyRequest().authenticated())
            .exceptionHandling(ex -> ex.authenticationEntryPoint(
                    new HttpStatusEntryPoint(HttpStatus.UNAUTHORIZED)))
            .addFilterBefore(new JwtAuthFilter(jwtService, staffSessionRegistry, actingRoleAllowed, piiAccessLog), UsernamePasswordAuthenticationFilter.class)
            // RequestLoggingFilter runs FIRST (before JwtAuthFilter) so the requestId MDC is set for
            // every request — including 401s — and it emits the one-line access log on the way out.
            .addFilterBefore(new RequestLoggingFilter(), JwtAuthFilter.class);
        return http.build();
    }
}
