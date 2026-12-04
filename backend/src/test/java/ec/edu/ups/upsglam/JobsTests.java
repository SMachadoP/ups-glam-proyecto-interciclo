package ec.edu.ups.upsglam;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.buffer.DefaultDataBufferFactory;
import org.springframework.http.HttpMethod;
import org.springframework.http.codec.multipart.FilePart;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

class JobsTests {
    Jobs jobs(Supabase db) {
        var jobs = new Jobs(db, new com.fasterxml.jackson.databind.ObjectMapper(),
            "http://localhost:5000", "test-key", 1024);
        jobs.ready = true;
        return jobs;
    }

    void stubDatabase(Supabase db) {
        when(db.rows("filters?id=eq.media&active=eq.true", null))
            .thenReturn(Mono.just(List.of(Map.of("id", "media"))));
        when(db.write(eq(HttpMethod.POST), eq("processing_jobs"), any(), isNull()))
            .thenReturn(Mono.just(List.of(Map.of("id", "job"))));
        when(db.write(eq(HttpMethod.PATCH), anyString(), any(), isNull()))
            .thenReturn(Mono.just(List.of()));
    }

    @Test
    void invalidImageIsRecordedAsFailedBeforeGpuLaunch() {
        var db = mock(Supabase.class);
        stubDatabase(db);
        var file = mock(FilePart.class);
        when(file.content()).thenReturn(Flux.just(new DefaultDataBufferFactory().wrap(new byte[0])));

        var response = jobs(db).accept("owner", file, "media", "{\"mask\":9}", 256).block();

        assertEquals("failed", response.get("status"));
        assertEquals("Archivo vacío.", response.get("error"));
        verify(db).write(eq(HttpMethod.POST), eq("processing_jobs"), any(), isNull());
        verify(db).write(eq(HttpMethod.PATCH), startsWith("processing_jobs?id=eq."),
            argThat(body -> body instanceof Map<?, ?> map && "failed".equals(map.get("status"))), isNull());
    }

    @Test
    void oversizedImageIsRecordedAsFailedWithClearError() {
        var db = mock(Supabase.class);
        stubDatabase(db);
        var file = mock(FilePart.class);
        when(file.content()).thenReturn(Flux.just(
            new DefaultDataBufferFactory().wrap(new byte[1025])));

        var response = jobs(db).accept("owner", file, "media", "{\"mask\":9}", 256).block();

        assertEquals("failed", response.get("status"));
        assertEquals("Archivo supera el tamaño máximo permitido.", response.get("error"));
        verify(db).write(eq(HttpMethod.POST), eq("processing_jobs"), any(), isNull());
        verify(db).write(eq(HttpMethod.PATCH), startsWith("processing_jobs?id=eq."),
            argThat(body -> body instanceof Map<?, ?> map
                && "failed".equals(map.get("status"))
                && "Archivo supera el tamaño máximo permitido.".equals(map.get("error"))), isNull());
    }

    @Test
    void fullBackendRecordsRequestAsRejected() {
        var db = mock(Supabase.class);
        stubDatabase(db);
        var jobs = jobs(db);
        jobs.slots.acquireUninterruptibly(8);
        var file = mock(FilePart.class);
        when(file.content()).thenReturn(Flux.just(new DefaultDataBufferFactory().wrap(new byte[]{1, 2, 3})));

        var response = jobs.accept("owner", file, "media", "{\"mask\":9}", 256).block();

        assertEquals("rejected", response.get("status"));
        verify(db).write(eq(HttpMethod.POST), eq("processing_jobs"), any(), isNull());
        verify(db).write(eq(HttpMethod.PATCH), startsWith("processing_jobs?id=eq."),
            argThat(body -> body instanceof Map<?, ?> map && "rejected".equals(map.get("status"))), isNull());
    }

    @Test
    void lockedGokuFilterIsRejectedBeforeRequestRegistration() {
        var db = mock(Supabase.class);
        when(db.rows("user_achievements?user_id=eq.owner&achievement_key=eq.goku_overlay&limit=1", null))
            .thenReturn(Mono.just(List.of()));
        var file = mock(FilePart.class);

        assertThrows(ApiError.class,
            () -> jobs(db).accept("owner", file, "goku_overlay", "{}", 256).block());

        verify(db, never()).write(any(), anyString(), any(), any());
    }
}
