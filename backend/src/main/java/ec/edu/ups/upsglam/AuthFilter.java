package ec.edu.ups.upsglam;
import java.util.*;
import org.springframework.stereotype.Component;
import org.springframework.web.server.*;
import org.springframework.core.annotation.Order;
import org.springframework.http.MediaType;
import reactor.core.publisher.Mono;
@Component @Order(-10)
public class AuthFilter implements WebFilter {
    final Supabase supabase;
    public AuthFilter(Supabase s){supabase=s;}
    public Mono<Void> filter(ServerWebExchange e,WebFilterChain chain){
        if(e.getRequest().getPath().value().equals("/health"))return chain.filter(e);
        String header=e.getRequest().getHeaders().getFirst("Authorization");
        if(header==null||!header.startsWith("Bearer "))return denied(e);
        String token=header.substring(7);
        return supabase.user(token).map(user->{
            e.getAttributes().put("uid",UUID.fromString(user.get("id").toString()).toString());e.getAttributes().put("jwt",token);return true;
        }).onErrorReturn(false).flatMap(ok->ok?chain.filter(e):denied(e));
    }
    Mono<Void> denied(ServerWebExchange e){
        e.getResponse().setStatusCode(org.springframework.http.HttpStatus.UNAUTHORIZED);e.getResponse().getHeaders().setContentType(MediaType.APPLICATION_JSON);
        return e.getResponse().writeWith(Mono.just(e.getResponse().bufferFactory().wrap("{\"status\":\"error\",\"error\":\"Sesión inválida o expirada.\"}".getBytes(java.nio.charset.StandardCharsets.UTF_8))));
    }
}
