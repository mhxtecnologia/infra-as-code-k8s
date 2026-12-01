package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func doRequest(t *testing.T, s *server, method, target string) (*httptest.ResponseRecorder, map[string]any) {
	t.Helper()
	rec := httptest.NewRecorder()
	s.routes().ServeHTTP(rec, httptest.NewRequest(method, target, nil))
	var body map[string]any
	if rec.Header().Get("Content-Type") == "application/json" {
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatalf("invalid JSON body %q: %v", rec.Body.String(), err)
		}
	}
	return rec, body
}

func TestIndexReportsVersionAndHostname(t *testing.T) {
	rec, body := doRequest(t, newServer("1.2.3", "pod-a"), http.MethodGet, "/")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	if body["version"] != "1.2.3" || body["hostname"] != "pod-a" {
		t.Fatalf("unexpected body: %v", body)
	}
	if got := rec.Header().Get("X-Content-Type-Options"); got != "nosniff" {
		t.Fatalf("X-Content-Type-Options = %q", got)
	}
}

func TestUnknownPathIsNotFound(t *testing.T) {
	rec, _ := doRequest(t, newServer("v", "h"), http.MethodGet, "/nope")
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", rec.Code)
	}
}

func TestOnlyGetIsAllowed(t *testing.T) {
	rec, _ := doRequest(t, newServer("v", "h"), http.MethodPost, "/livez")
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("status = %d, want 405", rec.Code)
	}
}

func TestReadinessFlipsDuringShutdown(t *testing.T) {
	s := newServer("v", "h")
	if rec, _ := doRequest(t, s, http.MethodGet, "/readyz"); rec.Code != http.StatusOK {
		t.Fatalf("ready status = %d, want 200", rec.Code)
	}
	s.ready.Store(false)
	if rec, _ := doRequest(t, s, http.MethodGet, "/readyz"); rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("shutting down status = %d, want 503", rec.Code)
	}
	// A liveness continua OK: o pod está saindo, não travado.
	if rec, _ := doRequest(t, s, http.MethodGet, "/livez"); rec.Code != http.StatusOK {
		t.Fatalf("live status = %d, want 200", rec.Code)
	}
}

func TestWorkValidatesDuration(t *testing.T) {
	cases := map[string]int{
		"/work?ms=abc": http.StatusBadRequest,
		"/work?ms=0":   http.StatusBadRequest,
		"/work?ms=-5":  http.StatusBadRequest,
		"/work?ms=501": http.StatusBadRequest,
		"/work?ms=5":   http.StatusOK,
		"/work":        http.StatusOK,
	}
	for target, want := range cases {
		t.Run(target, func(t *testing.T) {
			rec, _ := doRequest(t, newServer("v", "h"), http.MethodGet, target)
			if rec.Code != want {
				t.Fatalf("status = %d, want %d", rec.Code, want)
			}
		})
	}
}

func TestWorkBurnsCPUForRequestedTime(t *testing.T) {
	rec, body := doRequest(t, newServer("v", "h"), http.MethodGet, "/work?ms=20")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d", rec.Code)
	}
	if body["iterations"].(float64) < 1 {
		t.Fatalf("expected at least one iteration: %v", body)
	}
	if body["elapsed_ms"].(float64) < 20 {
		t.Fatalf("elapsed_ms = %v, want >= 20", body["elapsed_ms"])
	}
}
