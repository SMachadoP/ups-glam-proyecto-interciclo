package ec.edu.ups.upsglam;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import java.util.*;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.mock.http.server.reactive.MockServerHttpRequest;
import org.springframework.mock.web.server.MockServerWebExchange;
import reactor.core.publisher.Mono;
import reactor.test.StepVerifier;
class ApiTests {
    @Test void missingTokenIsRejected(){
        var db=mock(Supabase.class);var ex=MockServerWebExchange.from(MockServerHttpRequest.get("/api/history"));
        new AuthFilter(db).filter(ex,e->Mono.error(new AssertionError("No debe continuar"))).block();
        assertEquals(HttpStatus.UNAUTHORIZED,ex.getResponse().getStatusCode());verifyNoInteractions(db);
    }
    @Test void identityComesFromAuthServer(){
        var db=mock(Supabase.class);String uid=UUID.randomUUID().toString();when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        var ex=MockServerWebExchange.from(MockServerHttpRequest.get("/api/history").header("Authorization","Bearer token"));
        StepVerifier.create(new AuthFilter(db).filter(ex,e->{assertEquals(uid,e.getAttribute("uid"));return Mono.empty();})).verifyComplete();
    }
    @Test void invalidSessionDoesNotContinue(){
        var db=mock(Supabase.class);when(db.user("bad")).thenReturn(Mono.error(new RuntimeException()));
        var ex=MockServerWebExchange.from(MockServerHttpRequest.get("/api/me").header("Authorization","Bearer bad"));
        new AuthFilter(db).filter(ex,e->Mono.error(new AssertionError())).block();assertEquals(HttpStatus.UNAUTHORIZED,ex.getResponse().getStatusCode());
    }
    @Test void captionAndUuidValidated(){var api=new Api(mock(Supabase.class),mock(Jobs.class));assertThrows(ApiError.class,()->api.text(Map.of("caption"," "),"caption",1000));assertThrows(IllegalArgumentException.class,()->api.id("../path"));}
    @Test void hashIsSha256()throws Exception{assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",Jobs.sha("abc".getBytes()));}
    @Test void multipartUsesAuthenticatedOwner(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(jobs.accept(eq(uid),any(org.springframework.http.codec.multipart.FilePart.class),eq("media"),eq("{}"),eq(256)))
            .thenReturn(Mono.just(Map.of("request_id","task","status","queued")));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        var body=new org.springframework.http.client.MultipartBodyBuilder();
        body.part("image",new byte[]{1,2,3}).filename("rgb.png");body.part("filter","media");body.part("parameters","{}");body.part("threads","256");body.part("user_id",UUID.randomUUID().toString());
        client.post().uri("/api/process").header("Authorization","Bearer token")
            .body(org.springframework.web.reactive.function.BodyInserters.fromMultipartData(body.build()))
            .exchange().expectStatus().isAccepted().expectBody().jsonPath("$.request_id").isEqualTo("task");
        verify(jobs).accept(eq(uid),any(org.springframework.http.codec.multipart.FilePart.class),eq("media"),eq("{}"),eq(256));
    }
}
