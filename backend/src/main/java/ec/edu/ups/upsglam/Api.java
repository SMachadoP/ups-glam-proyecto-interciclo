package ec.edu.ups.upsglam;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.*;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.web.bind.annotation.*;
import org.springframework.http.*;
import org.springframework.http.codec.multipart.FilePart;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.*;
@RestController
public class Api {
    static final String GOKU_FILTER="goku_overlay";
    static final Set<String> FORUM_IDS=Set.of("logros","lluvia","vacaciones");
    static final ObjectMapper OPTIONS_JSON=new ObjectMapper();
    final Supabase db;final Jobs jobs;
    public Api(Supabase db,Jobs jobs){this.db=db;this.jobs=jobs;}
    String uid(ServerWebExchange e){return e.getAttribute("uid");}
    String jwt(ServerWebExchange e){return e.getAttribute("jwt");}
    String id(String s){return UUID.fromString(s).toString();}
    String text(Map<String,Object> body,String key,int max){Object raw=body.get(key);if(!(raw instanceof String s)||s.isBlank()||s.length()>max)throw new ApiError(400,key+" vacío o demasiado largo.");return s.trim();}
    static String fixedParameters(String filter){return switch(filter){
        case "media" -> "{\"mask\":9}";
        case "radial_zoom_blur" -> "{\"strength\":0.2}";
        case "ups_ilustrado" -> "{\"edge_strength\":1.5}";
        default -> "{}";
    };}
    static void validateFixedOptions(String filter,String parameters,String threads){
        if(threads!=null&&!"256".equals(threads.trim()))
            throw new ApiError(400,"La cantidad de hilos está fijada en 256.");
        if(parameters==null||parameters.isBlank())return;
        try{
            JsonNode supplied=OPTIONS_JSON.readTree(parameters);
            JsonNode fixed=OPTIONS_JSON.readTree(fixedParameters(filter));
            if(supplied==null||!supplied.isObject()||!supplied.equals(fixed))
                throw new ApiError(400,"Los parámetros no coinciden con la configuración fija del filtro.");
        }catch(JsonProcessingException ex){
            throw new ApiError(400,"parameters debe ser un objeto JSON válido.");
        }
    }
    Mono<Map<String,Object>> first(Mono<List<Map<String,Object>>> rows){return rows.flatMap(r->r.isEmpty()?Mono.error(new ApiError(404,"Recurso no encontrado o sin permiso.")):Mono.just(r.getFirst()));}
    @GetMapping("/health") public ResponseEntity<?> health(){return ResponseEntity.status(jobs.ready?200:503).body(Map.of("status",jobs.ready?"running":"initializing","service","upsglam-webflux"));}
    @GetMapping("/api/filters") public Mono<?> filters(ServerWebExchange e){
        return db.rows("filters?active=eq.true&order=sort_order",jwt(e)).flatMap(filters->{
            if(filters.stream().noneMatch(f->GOKU_FILTER.equals(f.get("id"))))return Mono.just(filters);
            return db.rows("user_achievements?user_id=eq."+uid(e)+"&achievement_key=eq."+GOKU_FILTER+"&limit=1",jwt(e))
                .map(achievements->achievements.isEmpty()?filters.stream().filter(f->!GOKU_FILTER.equals(f.get("id"))).toList():filters);
        });
    }
    @GetMapping("/api/me/achievements") public Mono<?> achievements(ServerWebExchange e){
        String owner=uid(e);
        return Mono.zip(
            db.rows("posts?select=id&user_id=eq."+owner+"&limit=3",jwt(e)),
            db.rows("user_achievements?user_id=eq."+owner+"&achievement_key=eq."+GOKU_FILTER+"&limit=1",jwt(e))
        ).map(rows->Map.of(
            "published_posts",Math.min(rows.getT1().size(),3),
            "goku_unlocked",!rows.getT2().isEmpty()
        ));
    }
    @GetMapping("/api/me") public Mono<?> me(ServerWebExchange e){
        return first(db.rows("profiles?id=eq."+uid(e),jwt(e))).flatMap(this::profileWithAvatar);
    }
    Mono<Map<String,Object>> profileWithAvatar(Map<String,Object> profile){
        var result=new LinkedHashMap<>(profile);
        Object avatarJob=profile.get("avatar_job_id");
        result.remove("avatar_job_id");
        result.put("avatar_url",null);
        if(avatarJob==null)return Mono.just(result);
        return jobs.own(avatarJob.toString(),profile.get("id").toString()).map(job->{
            result.put("avatar_url",job.get("result_url"));
            return result;
        });
    }
    @PatchMapping("/api/me") public Mono<?> profile(ServerWebExchange e,@RequestBody Map<String,Object> b){return first(db.write(HttpMethod.PATCH,"profiles?id=eq."+uid(e),Map.of("display_name",text(b,"display_name",60),"bio",String.valueOf(b.getOrDefault("bio","")).substring(0,Math.min(300,String.valueOf(b.getOrDefault("bio","")).length()))),jwt(e)));}
    @GetMapping("/api/users") public Mono<?> users(ServerWebExchange e,@RequestParam(name="query",defaultValue="")String query,@RequestParam(name="offset",defaultValue="0")int offset){
        String name=query.trim();
        if(name.length()>60||offset<0)throw new ApiError(400,"Búsqueda u offset inválido.");
        String path="profiles?select=id,display_name,bio";
        if(!name.isEmpty()){
            String escaped=name.replace("\\","\\\\").replace("\"","\\\"");
            path+="&display_name=ilike.%22*"+URLEncoder.encode(escaped,StandardCharsets.UTF_8).replace("+","%20")+"*%22";
        }
        return db.rows(path+"&order=display_name.asc&limit=50&offset="+offset,jwt(e));
    }
    @GetMapping("/api/users/{userId}") public Mono<?> publicProfile(ServerWebExchange e,@PathVariable("userId")UUID userId){
        return first(db.rows("profiles?select=id,display_name,bio,avatar_job_id&id=eq."+userId,jwt(e)))
            .flatMap(this::profileWithAvatar);
    }
    @GetMapping("/api/users/{userId}/posts") public Mono<?> publicPosts(ServerWebExchange e,@PathVariable("userId")UUID userId,@RequestParam(name="offset",defaultValue="0")int offset){
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("posts?select=*,profiles!posts_user_id_fkey(display_name),likes!likes_post_id_fkey(user_id),comments!comments_post_id_fkey(id)&user_id=eq."+userId+"&order=created_at.desc&limit=30&offset="+offset,jwt(e))
            .flatMapMany(Flux::fromIterable).concatMap(post->postImage(post,uid(e))).collectList();
    }
    @PostMapping(value="/api/process",consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    @ResponseStatus(HttpStatus.ACCEPTED)
    public Mono<?> process(ServerWebExchange e,@RequestPart("image") FilePart image,@RequestPart("filter") String filter,
         @RequestPart(value="parameters",required=false)String parameters,@RequestPart(value="threads",required=false)String threads){
        validateFixedOptions(filter,parameters,threads);
        return jobs.accept(uid(e),image,filter,fixedParameters(filter),256);
    }
    @PostMapping(value="/api/me/avatar",consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    @ResponseStatus(HttpStatus.ACCEPTED)
    public Mono<?> processAvatar(ServerWebExchange e,@RequestPart("image")FilePart image){
        return jobs.accept(uid(e),image,"ups_ilustrado",fixedParameters("ups_ilustrado"),256);
    }
    @PatchMapping("/api/me/avatar") public Mono<?> setAvatar(ServerWebExchange e,@RequestBody Map<String,Object>b){
        String job;
        try{job=id(text(b,"job_id",36));}catch(IllegalArgumentException ex){throw new ApiError(400,"job_id inválido.");}
        String owner=uid(e);
        return db.rows("processing_jobs?id=eq."+job+"&user_id=eq."+owner,null).flatMap(rows->{
            if(rows.isEmpty())return Mono.error(new ApiError(404,"Procesamiento no encontrado o sin permiso."));
            Map<String,Object> request=rows.getFirst();
            if(!"completed".equals(request.get("status")))return Mono.error(new ApiError(409,"La foto de perfil todavía se está procesando."));
            if(!"ups_ilustrado".equals(request.get("filter_id")))return Mono.error(new ApiError(400,"La foto de perfil debe procesarse con UPS ilustrado."));
            return first(db.write(HttpMethod.PATCH,"profiles?id=eq."+owner,Map.of("avatar_job_id",job),null));
        });
    }
    @GetMapping("/api/jobs/{id}") public Mono<?> job(ServerWebExchange e,@PathVariable String id){return jobs.own(id,uid(e));}
    @GetMapping("/api/history") public Mono<?> history(ServerWebExchange e,@RequestParam(defaultValue="0")int offset){
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("processing_jobs?user_id=eq."+uid(e)+"&order=created_at.desc&limit=20&offset="+offset,null)
            .flatMapMany(Flux::fromIterable).concatMap(jobs::enrich).collectList();
    }
    @GetMapping("/api/posts") public Mono<?> feed(ServerWebExchange e,@RequestParam(defaultValue="0")int offset){
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("posts?select=*,profiles!posts_user_id_fkey(display_name),likes!likes_post_id_fkey(user_id),comments!comments_post_id_fkey(id)&order=created_at.desc&limit=20&offset="+offset,jwt(e))
            .flatMapMany(Flux::fromIterable).concatMap(post->postImage(post,uid(e))).collectList();
    }
    @GetMapping("/api/me/posts") public Mono<?> ownPosts(ServerWebExchange e,@RequestParam(defaultValue="0")int offset){
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("posts?select=*,profiles!posts_user_id_fkey(display_name),likes!likes_post_id_fkey(user_id),comments!comments_post_id_fkey(id)&user_id=eq."+uid(e)+"&order=created_at.desc&limit=30&offset="+offset,jwt(e))
            .flatMapMany(Flux::fromIterable).concatMap(post->postImage(post,uid(e))).collectList();
    }
    @SuppressWarnings("unchecked")
    Mono<Map<String,Object>> postImage(Map<String,Object> post,String uid){
        return db.rows("processing_jobs?id=eq."+post.get("job_id"),null).flatMap(rows->{
            if(rows.isEmpty())return Mono.error(new ApiError(404,"Imagen no encontrada."));
            Map<String,Object> job=rows.getFirst();
            return db.signed((String)job.get("result_path")).map(url->{
                var result=new LinkedHashMap<>(post);result.put("image_url",url);
                result.put("filter_id",job.get("filter_id"));
                result.put("processing_status",job.get("status"));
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
    @PatchMapping("/api/posts/{postId}/job") public Mono<?> replacePostJob(ServerWebExchange e,@PathVariable("postId")String postId,@RequestBody Map<String,Object>b){
        String post=id(postId),nextJob;
        try{nextJob=id(text(b,"job_id",36));}catch(IllegalArgumentException ex){throw new ApiError(400,"job_id inválido.");}
        String owner=uid(e);
        return first(db.rows("posts?id=eq."+post+"&user_id=eq."+owner,jwt(e))).flatMap(existing->
            jobs.own(nextJob,owner).flatMap(job->{
                if(!"completed".equals(job.get("status")))return Mono.error(new ApiError(409,"El nuevo resultado todavía no está listo."));
                if(nextJob.equals(String.valueOf(existing.get("job_id"))))return Mono.error(new ApiError(400,"El resultado ya está asociado a esta publicación."));
                return first(db.write(HttpMethod.PATCH,"posts?id=eq."+post+"&user_id=eq."+owner,Map.of("job_id",nextJob),null));
            }));
    }
    @DeleteMapping("/api/posts/{id}") public Mono<?> delete(ServerWebExchange e,@PathVariable String id){return first(db.write(HttpMethod.DELETE,"posts?id=eq."+id(id)+"&user_id=eq."+uid(e),null,jwt(e)));}
    @PutMapping("/api/posts/{id}/like") public Mono<?> like(ServerWebExchange e,@PathVariable String id){
        String post=id(id);return db.rows("likes?post_id=eq."+post+"&user_id=eq."+uid(e),jwt(e)).flatMap(r->r.isEmpty()?db.write(HttpMethod.POST,"likes",Map.of("post_id",post,"user_id",uid(e)),jwt(e)):Mono.just(r));
    }
    @DeleteMapping("/api/posts/{id}/like") public Mono<?> unlike(ServerWebExchange e,@PathVariable String id){return db.write(HttpMethod.DELETE,"likes?post_id=eq."+id(id)+"&user_id=eq."+uid(e),null,jwt(e));}
    @GetMapping("/api/posts/{id}/comments") public Mono<?> comments(ServerWebExchange e,@PathVariable String id){return db.rows("comments?select=*,profiles(display_name)&post_id=eq."+id(id)+"&order=created_at.asc&limit=100",jwt(e));}
    @PostMapping("/api/posts/{id}/comments") public Mono<?> comment(ServerWebExchange e,@PathVariable String id,@RequestBody Map<String,Object>b){return first(db.write(HttpMethod.POST,"comments",Map.of("post_id",id(id),"user_id",uid(e),"body",text(b,"body",1000)),jwt(e)));}
    @DeleteMapping("/api/comments/{id}") public Mono<?> removeComment(ServerWebExchange e,@PathVariable String id){return first(db.write(HttpMethod.DELETE,"comments?id=eq."+id(id)+"&user_id=eq."+uid(e),null,jwt(e)));}
    @GetMapping("/api/forums") public Mono<?> forums(ServerWebExchange e){return db.rows("forums?order=sort_order",jwt(e));}
    @GetMapping("/api/forums/{forumId}/posts") public Mono<?> forumPosts(ServerWebExchange e,@PathVariable String forumId,@RequestParam(defaultValue="0")int offset){
        String forum=forumId(forumId);
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("forum_posts?select=*,profiles!forum_posts_user_id_fkey(display_name)&forum_id=eq."+forum+"&order=created_at.desc&limit=30&offset="+offset,jwt(e))
            .flatMapMany(Flux::fromIterable).concatMap(post->enrichForumPost(post,uid(e))).collectList();
    }
    @PostMapping("/api/forums/{forumId}/posts") public Mono<?> createForumPost(ServerWebExchange e,@PathVariable String forumId,@RequestBody Map<String,Object>b){
        String forum=forumId(forumId);
        return first(db.write(HttpMethod.POST,"forum_posts",Map.of(
            "forum_id",forum,"user_id",uid(e),"title",text(b,"title",120),"body",text(b,"body",2000)
        ),jwt(e)));
    }
    String forumId(String value){
        if(!FORUM_IDS.contains(value))throw new ApiError(404,"Foro no encontrado.");
        return value;
    }
    Mono<Map<String,Object>> enrichForumPost(Map<String,Object> post,String viewer){
        var result=new LinkedHashMap<>(post);
        Object sourcePost=post.get("source_post_id");
        if(sourcePost==null)return Mono.just(result);
        return db.rows("posts?id=eq."+id(sourcePost.toString()),null).flatMap(rows->{
            if(rows.isEmpty())return Mono.just(result);
            return postImage(rows.getFirst(),viewer).map(shared->{
                result.put("image_url",shared.get("image_url"));
                return result;
            });
        });
    }
    @GetMapping("/api/forum-posts/{id}/comments") public Mono<?> forumComments(ServerWebExchange e,@PathVariable String id){
        return db.rows("forum_comments?select=*,profiles!forum_comments_user_id_fkey(display_name)&forum_post_id=eq."+id(id)+"&order=created_at.asc&limit=100",jwt(e));
    }
    @PostMapping("/api/forum-posts/{id}/comments") public Mono<?> forumComment(ServerWebExchange e,@PathVariable String id,@RequestBody Map<String,Object>b){
        return first(db.write(HttpMethod.POST,"forum_comments",Map.of(
            "forum_post_id",id(id),"user_id",uid(e),"body",text(b,"body",1000)
        ),jwt(e)));
    }
    @DeleteMapping("/api/forum-comments/{id}") public Mono<?> removeForumComment(ServerWebExchange e,@PathVariable String id){
        return first(db.write(HttpMethod.DELETE,"forum_comments?id=eq."+id(id)+"&user_id=eq."+uid(e),null,jwt(e)));
    }
    @GetMapping("/api/notifications") public Mono<?> notifications(ServerWebExchange e,@RequestParam(defaultValue="0")int offset){
        if(offset<0)throw new ApiError(400,"offset inválido.");
        return db.rows("notifications?select=*,profiles!notifications_actor_id_fkey(display_name)&recipient_id=eq."+uid(e)+"&order=created_at.desc&limit=30&offset="+offset,jwt(e));
    }
    @GetMapping("/api/notifications/unread") public Mono<?> hasUnreadNotifications(ServerWebExchange e){
        return db.rows("notifications?select=id&recipient_id=eq."+uid(e)+"&read_at=is.null&limit=1",jwt(e))
            .map(rows->Map.of("has_unread",!rows.isEmpty()));
    }
    @PatchMapping("/api/notifications/{id}/read") public Mono<?> readNotification(ServerWebExchange e,@PathVariable String id){
        return first(db.write(HttpMethod.PATCH,"notifications?id=eq."+id(id)+"&recipient_id=eq."+uid(e),
            Map.of("read_at",java.time.Instant.now().toString()),jwt(e)));
    }
    @PatchMapping("/api/notifications/read-all") public Mono<?> readAllNotifications(ServerWebExchange e){
        return db.write(HttpMethod.PATCH,"notifications?recipient_id=eq."+uid(e)+"&read_at=is.null",
            Map.of("read_at",java.time.Instant.now().toString()),jwt(e))
            .map(rows->Map.of("updated",rows.size()));
    }
}
