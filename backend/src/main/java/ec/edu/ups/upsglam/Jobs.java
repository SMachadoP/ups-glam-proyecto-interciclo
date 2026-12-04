package ec.edu.ups.upsglam;
import java.time.*;
import java.util.*;
import java.util.concurrent.Semaphore;
import java.security.MessageDigest;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.buffer.*;
import org.springframework.http.*;
import org.springframework.http.client.MultipartBodyBuilder;
import org.springframework.http.codec.multipart.FilePart;
import org.springframework.stereotype.Service;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.web.reactive.function.client.WebClient;
import org.springframework.web.reactive.function.BodyInserters;
import reactor.core.publisher.*;
import reactor.core.scheduler.Schedulers;
import com.fasterxml.jackson.databind.ObjectMapper;
@Service
public class Jobs {
    final Supabase db;final ObjectMapper json;final WebClient gpu;final int maxBytes;
    final Semaphore slots=new Semaphore(8);
    volatile boolean ready=false;
    final org.slf4j.Logger log=org.slf4j.LoggerFactory.getLogger(getClass());
    public Jobs(Supabase db,ObjectMapper json,@Value("${app.gpu-url}")String url,@Value("${app.gpu-key}")String key,@Value("${app.max-image-bytes}")int max){
        this.db=db;this.json=json;this.maxBytes=max;
        gpu=WebClient.builder().baseUrl(url).defaultHeader("X-Internal-Key",key).codecs(c->c.defaultCodecs().maxInMemorySize(64*1024*1024)).build();
    }
    @EventListener(ApplicationReadyEvent.class)
    public void interrupted(){
        db.write(HttpMethod.PATCH,"processing_jobs?status=in.(queued,running)",Map.of("status","failed","error","Servidor reiniciado antes de completar la tarea.","finished_at",Instant.now().toString()),null)
          .doOnError(e->log.warn("Esperando Supabase y esquema SQL para recuperar el historial."))
          .retryWhen(reactor.util.retry.Retry.backoff(Long.MAX_VALUE,Duration.ofSeconds(2)).maxBackoff(Duration.ofSeconds(30)))
          .subscribe(r->{ready=true;log.info("Historial disponible; tareas interrumpidas marcadas: {}",r.size());});
    }
    Mono<byte[]> readImage(FilePart file){
        return DataBufferUtils.join(file.content(),maxBytes)
            .switchIfEmpty(Mono.error(new ApiError(400,"Archivo vacío."))).map(buffer->{
            try{
                byte[] data=new byte[buffer.readableByteCount()];buffer.read(data);
                if(data.length==0)throw new ApiError(400,"Archivo vacío.");
                return data;
            }finally{DataBufferUtils.release(buffer);}
        });
    }
    public Mono<Map<String,Object>> accept(String uid,FilePart file,String filter,String params,int threads){
        if(!ready)return Mono.error(new ApiError(503,"Inicializando historial. Revise Supabase y las migraciones SQL."));
        if(!filter.matches("[a-z_]{1,32}")||!List.of(128,256,512).contains(threads))return Mono.error(new ApiError(400,"Filtro o hilos inválidos."));
        Map<String,Object> parameters;
        try{parameters=json.readValue(params,new com.fasterxml.jackson.core.type.TypeReference<>(){});if(parameters==null)throw new IllegalArgumentException();}
        catch(Exception e){return Mono.error(new ApiError(400,"parameters debe ser un objeto JSON."));}
        Mono<Void> unlockCheck=Mono.empty();
        if("goku_overlay".equals(filter)){
            unlockCheck=db.rows("user_achievements?user_id=eq."+uid+"&achievement_key=eq.goku_overlay&limit=1",null)
                .flatMap(achievements->achievements.isEmpty()
                    ?Mono.error(new ApiError(403,"Publica 3 posts para desbloquear el filtro Goku."))
                    :Mono.empty());
        }
        return unlockCheck.then(Mono.defer(()->db.rows("filters?id=eq."+filter+"&active=eq.true",null))).flatMap(filters->{
            if(filters.isEmpty())return Mono.error(new ApiError(400,"Filtro desconocido."));
            String id=UUID.randomUUID().toString();Map<String,Object> job=new LinkedHashMap<>();
            job.put("id",id);job.put("user_id",uid);job.put("filter_id",filter);job.put("filter_version",1);
            job.put("parameters",parameters);job.put("threads",threads);job.put("status","queued");
            return db.write(HttpMethod.POST,"processing_jobs",job,null).flatMap(rows->{
                if(rows.isEmpty())throw new ApiError(502,"No se confirmó el registro de la solicitud.");
                return readImage(file).flatMap(data->{
                    if(!slots.tryAcquire()){
                        String error="Backend ocupado; la solicitud quedó registrada como rechazada.";
                        return db.write(HttpMethod.PATCH,"processing_jobs?id=eq."+id,
                                Map.of("status","rejected","error",error,"finished_at",Instant.now().toString()),null)
                            .thenReturn(Map.<String,Object>of("request_id",id,"user_id",uid,"status","rejected","error",error));
                    }
                    execute(id,uid,data,filter,parameters,threads).doFinally(signal->slots.release())
                        .subscribe(v->log.info("request_id={} user_id={} completed",id,uid),e->log.error("No se pudo persistir fallo request_id={}",id));
                    return Mono.just(Map.<String,Object>of("request_id",id,"user_id",uid,"status","queued"));
                }).onErrorResume(error->{
                    String message=error instanceof ApiError?error.getMessage()
                        :error instanceof DataBufferLimitException?"Archivo supera el tamaño máximo permitido."
                        :"No se pudo validar la imagen.";
                    return db.write(HttpMethod.PATCH,"processing_jobs?id=eq."+id,
                            Map.of("status","failed","error",message,"finished_at",Instant.now().toString()),null)
                        .thenReturn(Map.<String,Object>of("request_id",id,"user_id",uid,"status","failed","error",message));
                });
            });
        });
    }
    Mono<Void> execute(String id,String uid,byte[] data,String filter,Map<String,Object> params,int threads){
        String prefix=uid+"/"+id+"/",original=prefix+"original.png",result=prefix+"result.png";
        var body=new MultipartBodyBuilder();body.part("request_id",id);body.part("user_id",uid);body.part("filter",filter);
        try{body.part("parameters",json.writeValueAsString(params));}catch(Exception e){return Mono.error(e);}
        body.part("threads",String.valueOf(threads));body.part("image",data).filename("input.bin").contentType(MediaType.APPLICATION_OCTET_STREAM);
        return db.write(HttpMethod.PATCH,"processing_jobs?id=eq."+id,Map.of("status","running"),null)
            .then(gpu.post().uri("/process").body(BodyInserters.fromMultipartData(body.build())).retrieve()
                .onStatus(s->s.isError(),r->r.bodyToMono(Map.class).defaultIfEmpty(Map.of()).map(m->new ApiError(r.statusCode().value(),String.valueOf(m.getOrDefault("error","Fallo GPU.")))))
                .bodyToMono(Map.class).timeout(Duration.ofSeconds(175)))
            .flatMap(response->{
                @SuppressWarnings("unchecked") Map<String,Object> m=(Map<String,Object>)response.get("metrics");
                if(m==null||!id.equals(m.get("request_id"))||!uid.equals(m.get("user_id"))||!"pycuda_real".equals(m.get("backend")))return Mono.error(new ApiError(502,"Métricas GPU inconsistentes."));
                Map<String,Object> record=new LinkedHashMap<>();record.put("request_id",id);record.put("user_id",uid);
                for(String key:List.of("width","height","block","grid","total_threads","kernel_ms"))record.put(key,m.get(key));
                record.put("details",m);
                return db.write(HttpMethod.POST,"gpu_metrics",record,null)
                    .then(Mono.zip(gpu.get().uri("/files/"+id+"/original").retrieve().bodyToMono(byte[].class),
                                   gpu.get().uri("/files/"+id+"/result").retrieve().bodyToMono(byte[].class)))
                    .flatMap(images->Mono.fromCallable(()->{
                        if(!sha(images.getT2()).equals(m.get("sha256_result")))throw new ApiError(502,"Hash de resultado incorrecto.");
                        return images;
                    }).subscribeOn(Schedulers.boundedElastic()))
                    .flatMap(images->db.upload(original,images.getT1()).then(db.upload(result,images.getT2())))
                    .then(db.write(HttpMethod.PATCH,"processing_jobs?id=eq."+id,Map.of("status","completed","original_path",original,"result_path",result,
                         "sha256_result",m.get("sha256_result"),"finished_at",Instant.now().toString()),null)).then();
            }).timeout(Duration.ofSeconds(280))
            .onErrorResume(e->{
                String state=e instanceof ApiError a&&a.status==429?"rejected":"failed";
                String message=e instanceof ApiError?e.getMessage():"Fallo de procesamiento o integración. Revise registros del servidor.";
                log.warn("request_id={} user_id={} status={} cause={}",id,uid,state,e.getClass().getSimpleName());
                return db.remove(List.of(original,result)).onErrorResume(ignored->Mono.empty())
                    .then(db.write(HttpMethod.PATCH,"processing_jobs?id=eq."+id,Map.of("status",state,"error",message,"finished_at",Instant.now().toString()),null)).then();
            });
    }
    static String sha(byte[] b)throws Exception{return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(b));}
    public Mono<Map<String,Object>> own(String id,String uid){
        id=UUID.fromString(id).toString();
        return db.rows("processing_jobs?id=eq."+id+"&user_id=eq."+uid,null).flatMap(rows->rows.isEmpty()?Mono.error(new ApiError(404,"Solicitud no encontrada.")):enrich(rows.getFirst()));
    }
    public Mono<Map<String,Object>> enrich(Map<String,Object> row){
        var copy=new LinkedHashMap<>(row);
        return Mono.zip(db.signed((String)row.get("original_path")),db.signed((String)row.get("result_path")),
                db.rows("gpu_metrics?request_id=eq."+row.get("id"),null))
            .map(t->{copy.put("request_id",row.get("id"));copy.put("original_url",t.getT1());copy.put("result_url",t.getT2());
                copy.put("metrics",t.getT3().isEmpty()?null:t.getT3().getFirst());return copy;});
    }
}
