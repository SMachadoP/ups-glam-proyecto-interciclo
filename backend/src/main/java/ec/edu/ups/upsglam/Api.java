package ec.edu.ups.upsglam;
import java.util.*;
import org.springframework.web.bind.annotation.*;
import org.springframework.http.*;
import org.springframework.http.codec.multipart.FilePart;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.*;
@RestController
public class Api {
    final Supabase db;final Jobs jobs;
    public Api(Supabase db,Jobs jobs){this.db=db;this.jobs=jobs;}
    String uid(ServerWebExchange e){return e.getAttribute("uid");}
    String jwt(ServerWebExchange e){return e.getAttribute("jwt");}
    String id(String s){return UUID.fromString(s).toString();}
    String text(Map<String,Object> body,String key,int max){Object raw=body.get(key);if(!(raw instanceof String s)||s.isBlank()||s.length()>max)throw new ApiError(400,key+" vacío o demasiado largo.");return s.trim();}
    Mono<Map<String,Object>> first(Mono<List<Map<String,Object>>> rows){return rows.flatMap(r->r.isEmpty()?Mono.error(new ApiError(404,"Recurso no encontrado o sin permiso.")):Mono.just(r.getFirst()));}
    @GetMapping("/health") public ResponseEntity<?> health(){return ResponseEntity.status(jobs.ready?200:503).body(Map.of("status",jobs.ready?"running":"initializing","service","upsglam-webflux"));}
    @GetMapping("/api/filters") public Mono<?> filters(ServerWebExchange e){return db.rows("filters?order=sort_order",jwt(e));}
    @GetMapping("/api/me") public Mono<?> me(ServerWebExchange e){return first(db.rows("profiles?id=eq."+uid(e),jwt(e)));}
    @PatchMapping("/api/me") public Mono<?> profile(ServerWebExchange e,@RequestBody Map<String,Object> b){return first(db.write(HttpMethod.PATCH,"profiles?id=eq."+uid(e),Map.of("display_name",text(b,"display_name",60),"bio",String.valueOf(b.getOrDefault("bio","")).substring(0,Math.min(300,String.valueOf(b.getOrDefault("bio","")).length()))),jwt(e)));}
    @PostMapping(value="/api/process",consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    @ResponseStatus(HttpStatus.ACCEPTED)
    public Mono<?> process(ServerWebExchange e,@RequestPart("image") FilePart image,@RequestPart("filter") String filter,
         @RequestPart(value="parameters",required=false)String parameters,@RequestPart(value="threads",required=false)String threads){
        return jobs.accept(uid(e),image,filter,parameters==null?"{}":parameters,threads==null?256:Integer.parseInt(threads));
    }
    @GetMapping("/api/jobs/{id}") public Mono<?> job(ServerWebExchange e,@PathVariable String id){return jobs.own(id,uid(e));}
    @GetMapping("/api/history") public Mono<?> history(ServerWebExchange e,@RequestParam(defaultValue="0")int offset){
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("processing_jobs?user_id=eq."+uid(e)+"&order=created_at.desc&limit=20&offset="+offset,null)
            .flatMapMany(Flux::fromIterable).concatMap(jobs::enrich).collectList();
    }
    @GetMapping("/api/posts") public Mono<?> feed(ServerWebExchange e,@RequestParam(defaultValue="0")int offset){
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("posts?select=*,profiles(display_name),likes(user_id),comments(id)&order=created_at.desc&limit=20&offset="+offset,jwt(e))
            .flatMapMany(Flux::fromIterable).concatMap(post->postImage(post,uid(e))).collectList();
    }
    @SuppressWarnings("unchecked")
    Mono<Map<String,Object>> postImage(Map<String,Object> post,String uid){
        return db.rows("processing_jobs?id=eq."+post.get("job_id"),null).flatMap(rows->{
            if(rows.isEmpty())return Mono.error(new ApiError(404,"Imagen no encontrada."));
            return db.signed((String)rows.getFirst().get("result_path")).map(url->{
                var result=new LinkedHashMap<>(post);result.put("image_url",url);
                List<Map<String,Object>> likes=(List<Map<String,Object>>)post.getOrDefault("likes",List.of());
                result.put("likes_count",likes.size());result.put("liked",likes.stream().anyMatch(l->uid.equals(l.get("user_id"))));
                result.put("comments_count",((List<?>)post.getOrDefault("comments",List.of())).size());result.remove("likes");result.remove("comments");return result;
            });
        });
    }
    @PostMapping("/api/posts") public Mono<?> publish(ServerWebExchange e,@RequestBody Map<String,Object>b){
        String job=id(text(b,"job_id",36)),caption=text(b,"caption",1000);
        return jobs.own(job,uid(e)).flatMap(j->{if(!"completed".equals(j.get("status")))return Mono.error(new ApiError(409,"La imagen aún no está lista."));
            return first(db.write(HttpMethod.POST,"posts",Map.of("user_id",uid(e),"job_id",job,"caption",caption),jwt(e)));});
    }
    @PatchMapping("/api/posts/{id}") public Mono<?> edit(ServerWebExchange e,@PathVariable String id,@RequestBody Map<String,Object>b){return first(db.write(HttpMethod.PATCH,"posts?id=eq."+id(id)+"&user_id=eq."+uid(e),Map.of("caption",text(b,"caption",1000)),jwt(e)));}
    @DeleteMapping("/api/posts/{id}") public Mono<?> delete(ServerWebExchange e,@PathVariable String id){return first(db.write(HttpMethod.DELETE,"posts?id=eq."+id(id)+"&user_id=eq."+uid(e),null,jwt(e)));}
    @PutMapping("/api/posts/{id}/like") public Mono<?> like(ServerWebExchange e,@PathVariable String id){
        String post=id(id);return db.rows("likes?post_id=eq."+post+"&user_id=eq."+uid(e),jwt(e)).flatMap(r->r.isEmpty()?db.write(HttpMethod.POST,"likes",Map.of("post_id",post,"user_id",uid(e)),jwt(e)):Mono.just(r));
    }
    @DeleteMapping("/api/posts/{id}/like") public Mono<?> unlike(ServerWebExchange e,@PathVariable String id){return db.write(HttpMethod.DELETE,"likes?post_id=eq."+id(id)+"&user_id=eq."+uid(e),null,jwt(e));}
    @GetMapping("/api/posts/{id}/comments") public Mono<?> comments(ServerWebExchange e,@PathVariable String id){return db.rows("comments?select=*,profiles(display_name)&post_id=eq."+id(id)+"&order=created_at.asc&limit=100",jwt(e));}
    @PostMapping("/api/posts/{id}/comments") public Mono<?> comment(ServerWebExchange e,@PathVariable String id,@RequestBody Map<String,Object>b){return first(db.write(HttpMethod.POST,"comments",Map.of("post_id",id(id),"user_id",uid(e),"body",text(b,"body",1000)),jwt(e)));}
    @DeleteMapping("/api/comments/{id}") public Mono<?> removeComment(ServerWebExchange e,@PathVariable String id){return first(db.write(HttpMethod.DELETE,"comments?id=eq."+id(id)+"&user_id=eq."+uid(e),null,jwt(e)));}
}
