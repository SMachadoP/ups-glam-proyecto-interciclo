package ec.edu.ups.upsglam;
import java.util.Map;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ServerWebInputException;
import org.springframework.core.io.buffer.DataBufferLimitException;
@RestControllerAdvice
public class Errors {
    @ExceptionHandler(ApiError.class)
    ResponseEntity<?> api(ApiError e){return ResponseEntity.status(e.status).body(Map.of("status","error","error",e.getMessage()));}
    @ExceptionHandler({IllegalArgumentException.class,ServerWebInputException.class})
    ResponseEntity<?> bad(Exception e){return ResponseEntity.badRequest().body(Map.of("status","error","error","Solicitud o parámetros inválidos."));}
    @ExceptionHandler(DataBufferLimitException.class)
    ResponseEntity<?> large(Exception e){return ResponseEntity.status(413).body(Map.of("status","error","error","Archivo demasiado grande."));}
    @ExceptionHandler(Exception.class)
    ResponseEntity<?> other(Exception e){org.slf4j.LoggerFactory.getLogger(getClass()).error("Fallo del servicio",e);return ResponseEntity.status(503).body(Map.of("status","error","error","Servicio no disponible. Consulte el historial antes de reintentar."));}
}
