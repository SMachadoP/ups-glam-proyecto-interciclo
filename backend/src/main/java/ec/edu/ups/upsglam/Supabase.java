package ec.edu.ups.upsglam;
import java.net.URI;
import java.time.Duration;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.http.*;
import org.springframework.stereotype.Component;
import org.springframework.web.reactive.function.client.*;
import reactor.core.publisher.Mono;
@Component
public class Supabase {
    final String url,publicKey,secret,bucket;
    final WebClient http=WebClient.builder().codecs(c->c.defaultCodecs().maxInMemorySize(64*1024*1024)).build();
    static final ParameterizedTypeReference<List<Map<String,Object>>> ROWS=new ParameterizedTypeReference<>(){};
    public Supabase(@Value("${app.supabase-url}")String url,@Value("${app.public-key}")String publicKey,
        @Value("${app.secret-key}")String secret,@Value("${app.storage-bucket}")String bucket){
        this.url=url.replaceAll("/$","");this.publicKey=publicKey;this.secret=secret;this.bucket=bucket;
    }
    WebClient.RequestBodySpec request(HttpMethod method,String path,String token){
        boolean server=token==null;String key=server?secret:publicKey;
        var r=http.method(method).uri(URI.create(url+path)).header("apikey",key);
        if(!server || secret.startsWith("eyJ"))r.header("Authorization","Bearer "+(server?secret:token));
        return r;
    }
    WebClient.ResponseSpec checked(WebClient.RequestHeadersSpec<?> spec){
        return spec.retrieve().onStatus(s->s.isError(),r->r.bodyToMono(String.class).defaultIfEmpty("")
            .map(body->new ApiError(r.statusCode().value()==401?401:r.statusCode().value()==403?403:502,
                                  "Supabase rechazó la operación (HTTP "+r.statusCode().value()+").")));
    }
    public Mono<Map> user(String token){return checked(request(HttpMethod.GET,"/auth/v1/user",token)).bodyToMono(Map.class).timeout(Duration.ofSeconds(15));}
    public Mono<List<Map<String,Object>>> rows(String path,String token){return checked(request(HttpMethod.GET,"/rest/v1/"+path,token)).bodyToMono(ROWS).timeout(Duration.ofSeconds(20));}
    public Mono<List<Map<String,Object>>> write(HttpMethod method,String path,Object body,String token){
        String prefer=method==HttpMethod.POST&&path.equals("likes")?"resolution=ignore-duplicates,return=representation":"return=representation";
        var req=request(method,"/rest/v1/"+path,token).header("Prefer",prefer);
        return checked(body==null?req:req.contentType(MediaType.APPLICATION_JSON).bodyValue(body)).bodyToMono(ROWS).defaultIfEmpty(List.of()).timeout(Duration.ofSeconds(20));
    }
    public Mono<Void> upload(String path,byte[] bytes){return checked(request(HttpMethod.POST,"/storage/v1/object/"+bucket+"/"+path,null)
        .contentType(MediaType.IMAGE_PNG).header("x-upsert","false").bodyValue(bytes)).bodyToMono(String.class).then().timeout(Duration.ofSeconds(45));}
    public Mono<Void> remove(List<String> paths){return checked(request(HttpMethod.DELETE,"/storage/v1/object/"+bucket,null)
        .contentType(MediaType.APPLICATION_JSON).bodyValue(Map.of("prefixes",paths))).bodyToMono(String.class).then().timeout(Duration.ofSeconds(20));}
    public Mono<String> signed(String path){
        if(path==null||path.isBlank())return Mono.just("");
        return checked(request(HttpMethod.POST,"/storage/v1/object/sign/"+bucket+"/"+path,null)
            .contentType(MediaType.APPLICATION_JSON).bodyValue(Map.of("expiresIn",600))).bodyToMono(Map.class)
            .map(m->{String s=m.get("signedURL").toString();return s.startsWith("http")?s:url+"/storage/v1"+s;});
    }
}
