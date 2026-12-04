package ec.edu.ups.upsglam;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import java.util.*;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.mock.http.server.reactive.MockServerHttpRequest;
import org.springframework.mock.web.server.MockServerWebExchange;
import reactor.core.publisher.Mono;
import reactor.test.StepVerifier;
class ApiTests {
    @Test void radialZoomBlurUsesFixedServerParameters(){
        assertEquals("{\"strength\":0.2}",Api.fixedParameters("radial_zoom_blur"));
        assertEquals("{}",Api.fixedParameters("goku_overlay"));
        assertDoesNotThrow(()->Api.validateFixedOptions("media","{\"mask\":9}","256"));
        assertDoesNotThrow(()->Api.validateFixedOptions("nitidez",null,null));
    }
    @Test void processingRejectsOptionsThatDifferFromTheServerConfiguration(){
        assertThrows(ApiError.class,()->Api.validateFixedOptions("media","{\"mask\":5}","256"));
        assertThrows(ApiError.class,()->Api.validateFixedOptions("media","not-json","256"));
        assertThrows(ApiError.class,()->Api.validateFixedOptions("media","{\"mask\":9}","512"));
    }
    @Test void processingDoesNotRegisterRequestsWithOverriddenOptions(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);
        var exchange=MockServerWebExchange.from(MockServerHttpRequest.post("/api/process"));
        assertThrows(ApiError.class,()->new Api(db,jobs).process(
            exchange,mock(org.springframework.http.codec.multipart.FilePart.class),"media","{\"mask\":5}","256"));
        verifyNoInteractions(jobs);
    }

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
    @Test void feedUsesExplicitForeignKeyRelationships(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String query="posts?select=*,profiles!posts_user_id_fkey(display_name),likes!likes_post_id_fkey(user_id),comments!comments_post_id_fkey(id)&order=created_at.desc&limit=20&offset=0";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of()));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/posts").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().json("[]");
        verify(db).rows(query,"token");
    }
    @Test void ownPostsQueryIsRestrictedToAuthenticatedUser(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String query="posts?select=*,profiles!posts_user_id_fkey(display_name),likes!likes_post_id_fkey(user_id),comments!comments_post_id_fkey(id)&user_id=eq."+uid+"&order=created_at.desc&limit=30&offset=0";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of()));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/me/posts").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().json("[]");
        verify(db).rows(query,"token");
    }
    @Test void userSearchReturnsAuthenticatedProfileMatches(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String query="profiles?select=id,display_name,bio&display_name=ilike.%22*ana%20maria*%22&order=display_name.asc&limit=50&offset=0";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of(Map.of("display_name","Ana"))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri(uriBuilder->uriBuilder.path("/api/users").queryParam("query","ana maria").build())
            .header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().jsonPath("$[0].display_name").isEqualTo("Ana");
        verify(db).rows(query,"token");
    }
    @Test void publicProfileReadsOnlyPublicProfileFields(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String query="profiles?select=id,display_name,bio,avatar_job_id&id=eq."+uid;
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",UUID.randomUUID().toString())));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of(Map.of("id",uid,"display_name","Ana","bio","Fotografía"))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/users/"+uid).header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().jsonPath("$.display_name").isEqualTo("Ana");
        verify(db).rows(query,"token");
    }
    @Test void profileResponseSignsItsCompletedAvatarJob(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String avatarJob=UUID.randomUUID().toString();
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows("profiles?id=eq."+uid,"token")).thenReturn(Mono.just(List.of(
            Map.of("id",uid,"display_name","Ana","bio","","avatar_job_id",avatarJob)
        )));
        when(jobs.own(avatarJob,uid)).thenReturn(Mono.just(Map.of(
            "status","completed","result_url","https://example.test/avatar.png"
        )));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/me").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody()
            .jsonPath("$.avatar_url").isEqualTo("https://example.test/avatar.png")
            .jsonPath("$.avatar_job_id").doesNotExist();
        verify(jobs).own(avatarJob,uid);
    }
    @Test void avatarCanOnlyUseTheOwnersCompletedUpsIllustratedJob(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String job=UUID.randomUUID().toString();
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows("processing_jobs?id=eq."+job+"&user_id=eq."+uid,null))
            .thenReturn(Mono.just(List.of(Map.of("status","completed","filter_id","ups_ilustrado"))));
        when(db.write(HttpMethod.PATCH,"profiles?id=eq."+uid,Map.of("avatar_job_id",job),null))
            .thenReturn(Mono.just(List.of(Map.of("id",uid,"avatar_job_id",job))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.patch().uri("/api/me/avatar").header("Authorization","Bearer token")
            .bodyValue(Map.of("job_id",job)).exchange().expectStatus().isOk()
            .expectBody().jsonPath("$.avatar_job_id").isEqualTo(job);
        verify(db).write(HttpMethod.PATCH,"profiles?id=eq."+uid,Map.of("avatar_job_id",job),null);
    }
    @Test void avatarRejectsIncompleteJob(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String job=UUID.randomUUID().toString();
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows("processing_jobs?id=eq."+job+"&user_id=eq."+uid,null))
            .thenReturn(Mono.just(List.of(Map.of("status","running","filter_id","ups_ilustrado"))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.patch().uri("/api/me/avatar").header("Authorization","Bearer token")
            .bodyValue(Map.of("job_id",job)).exchange().expectStatus().isEqualTo(409);
        verify(db,never()).write(any(),anyString(),any(),any());
    }
    @Test void publicProfilePostsAreScopedToSelectedUser(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String viewer=UUID.randomUUID().toString();String profile=UUID.randomUUID().toString();
        String query="posts?select=*,profiles!posts_user_id_fkey(display_name),likes!likes_post_id_fkey(user_id),comments!comments_post_id_fkey(id)&user_id=eq."+profile+"&order=created_at.desc&limit=30&offset=0";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",viewer)));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of()));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/users/"+profile+"/posts").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().json("[]");
        verify(db).rows(query,"token");
    }
    @Test void postFilterReplacementRequiresAnOwnedCompletedJob(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String owner=UUID.randomUUID().toString();
        String post=UUID.randomUUID().toString(),oldJob=UUID.randomUUID().toString(),newJob=UUID.randomUUID().toString();
        String postQuery="posts?id=eq."+post+"&user_id=eq."+owner;
        String updateQuery="posts?id=eq."+post+"&user_id=eq."+owner;
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",owner)));
        when(db.rows(postQuery,"token")).thenReturn(Mono.just(List.of(Map.of("job_id",oldJob))));
        when(jobs.own(newJob,owner)).thenReturn(Mono.just(Map.of("status","completed","filter_id","laplaciano")));
        when(db.write(HttpMethod.PATCH,updateQuery,Map.of("job_id",newJob),null))
            .thenReturn(Mono.just(List.of(Map.of("id",post,"job_id",newJob))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.patch().uri("/api/posts/"+post+"/job").header("Authorization","Bearer token")
            .bodyValue(Map.of("job_id",newJob)).exchange().expectStatus().isOk()
            .expectBody().jsonPath("$.job_id").isEqualTo(newJob);
        verify(db).rows(postQuery,"token");
        verify(jobs).own(newJob,owner);
        verify(db).write(HttpMethod.PATCH,updateQuery,Map.of("job_id",newJob),null);
        verify(jobs,never()).own(oldJob,owner);
    }
    @Test void postFilterReplacementRejectsIncompleteJob(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String owner=UUID.randomUUID().toString();
        String post=UUID.randomUUID().toString(),newJob=UUID.randomUUID().toString();
        String query="posts?id=eq."+post+"&user_id=eq."+owner;
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",owner)));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of(Map.of("job_id",UUID.randomUUID().toString()))));
        when(jobs.own(newJob,owner)).thenReturn(Mono.just(Map.of("status","running")));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.patch().uri("/api/posts/"+post+"/job").header("Authorization","Bearer token")
            .bodyValue(Map.of("job_id",newJob)).exchange().expectStatus().isEqualTo(409);
        verify(db,never()).write(any(),anyString(),any(),any());
    }
    @Test void filterCatalogHidesInactiveHistoricalFilters(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String query="filters?active=eq.true&order=sort_order";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of(Map.of("id","radial_zoom_blur"))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/filters").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().jsonPath("$[0].id").isEqualTo("radial_zoom_blur");
        verify(db).rows(query,"token");
    }
    @Test void filterCatalogHidesGokuUntilAchievementIsEarned(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String catalog="filters?active=eq.true&order=sort_order";
        String achievement="user_achievements?user_id=eq."+uid+"&achievement_key=eq.goku_overlay&limit=1";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows(catalog,"token")).thenReturn(Mono.just(List.of(
            Map.of("id","media"),Map.of("id","goku_overlay")
        )));
        when(db.rows(achievement,"token")).thenReturn(Mono.just(List.of()));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/filters").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().json("[{\"id\":\"media\"}]");
        verify(db).rows(achievement,"token");
    }
    @Test void forumsAreAvailableAndPostsAreScopedToOneForum(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String query="forum_posts?select=*,profiles!forum_posts_user_id_fkey(display_name)&forum_id=eq.lluvia&order=created_at.desc&limit=30&offset=0";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows("forums?order=sort_order","token")).thenReturn(Mono.just(List.of(Map.of("id","lluvia"))));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of(Map.of("title","¿Llueve?"))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/forums").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().jsonPath("$[0].id").isEqualTo("lluvia");
        client.get().uri("/api/forums/lluvia/posts").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().jsonPath("$[0].title").isEqualTo("¿Llueve?");
        verify(db).rows(query,"token");
    }
    @Test void forumPostUsesAuthenticatedAuthor(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        Map<String,Object> body=Map.of("forum_id","logros","user_id",uid,"title","Mi logro","body","Desbloqueé el filtro.");
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.write(HttpMethod.POST,"forum_posts",body,"token"))
            .thenReturn(Mono.just(List.of(Map.of("id",UUID.randomUUID().toString()))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.post().uri("/api/forums/logros/posts").header("Authorization","Bearer token")
            .bodyValue(Map.of("title","Mi logro","body","Desbloqueé el filtro."))
            .exchange().expectStatus().isOk().expectBody().jsonPath("$.id").exists();
        verify(db).write(HttpMethod.POST,"forum_posts",body,"token");
    }
    @Test void unreadNotificationCheckUsesAuthenticatedRecipient(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String query="notifications?select=id&recipient_id=eq."+uid+"&read_at=is.null&limit=1";
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.rows(query,"token")).thenReturn(Mono.just(List.of(Map.of("id",UUID.randomUUID().toString()))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.get().uri("/api/notifications/unread").header("Authorization","Bearer token")
            .exchange().expectStatus().isOk().expectBody().jsonPath("$.has_unread").isEqualTo(true);
        verify(db).rows(query,"token");
    }
    @Test void forumCommentUsesAuthenticatedAuthor(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        String forumPost=UUID.randomUUID().toString();
        Map<String,Object> body=Map.of("forum_post_id",forumPost,"user_id",uid,"body","Buen dato.");
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(db.write(HttpMethod.POST,"forum_comments",body,"token"))
            .thenReturn(Mono.just(List.of(Map.of("id",UUID.randomUUID().toString()))));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        client.post().uri("/api/forum-posts/"+forumPost+"/comments")
            .header("Authorization","Bearer token").bodyValue(Map.of("body","Buen dato."))
            .exchange().expectStatus().isOk().expectBody().jsonPath("$.id").exists();
        verify(db).write(HttpMethod.POST,"forum_comments",body,"token");
    }
    @Test void captionAndUuidValidated(){var api=new Api(mock(Supabase.class),mock(Jobs.class));assertThrows(ApiError.class,()->api.text(Map.of("caption"," "),"caption",1000));assertThrows(IllegalArgumentException.class,()->api.id("../path"));}
    @Test void hashIsSha256()throws Exception{assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",Jobs.sha("abc".getBytes()));}
    @Test void multipartUsesAuthenticatedOwnerAndFixedOptions(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(jobs.accept(eq(uid),any(org.springframework.http.codec.multipart.FilePart.class),eq("media"),eq("{\"mask\":9}"),eq(256)))
            .thenReturn(Mono.just(Map.of("request_id","task","status","queued")));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        var body=new org.springframework.http.client.MultipartBodyBuilder();
        body.part("image",new byte[]{1,2,3}).filename("rgb.png");body.part("filter","media");body.part("parameters","{\"mask\":9}");body.part("threads","256");body.part("user_id",UUID.randomUUID().toString());
        client.post().uri("/api/process").header("Authorization","Bearer token")
            .body(org.springframework.web.reactive.function.BodyInserters.fromMultipartData(body.build()))
            .exchange().expectStatus().isAccepted().expectBody().jsonPath("$.request_id").isEqualTo("task");
        verify(jobs).accept(eq(uid),any(org.springframework.http.codec.multipart.FilePart.class),eq("media"),eq("{\"mask\":9}"),eq(256));
    }
    @Test void avatarProcessingAlwaysUsesUpsIllustratedAndFixedThreads(){
        var db=mock(Supabase.class);var jobs=mock(Jobs.class);String uid=UUID.randomUUID().toString();
        when(db.user("token")).thenReturn(Mono.just(Map.of("id",uid)));
        when(jobs.accept(eq(uid),any(org.springframework.http.codec.multipart.FilePart.class),
            eq("ups_ilustrado"),eq("{\"edge_strength\":1.5}"),eq(256)))
            .thenReturn(Mono.just(Map.of("request_id","avatar-job","status","queued")));
        var client=org.springframework.test.web.reactive.server.WebTestClient.bindToController(new Api(db,jobs))
            .controllerAdvice(new Errors()).webFilter(new AuthFilter(db)).build();
        var body=new org.springframework.http.client.MultipartBodyBuilder();
        body.part("image",new byte[]{1,2,3}).filename("profile.png");
        client.post().uri("/api/me/avatar").header("Authorization","Bearer token")
            .body(org.springframework.web.reactive.function.BodyInserters.fromMultipartData(body.build()))
            .exchange().expectStatus().isAccepted().expectBody()
            .jsonPath("$.request_id").isEqualTo("avatar-job");
        verify(jobs).accept(eq(uid),any(org.springframework.http.codec.multipart.FilePart.class),
            eq("ups_ilustrado"),eq("{\"edge_strength\":1.5}"),eq(256));
    }
}
