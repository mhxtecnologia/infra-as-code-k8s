package main

import (
	"crypto/sha256"
	"encoding/json"
	"net/http"
	"strconv"
	"sync/atomic"
	"time"
)

// Limites do endpoint /work: o pedido de carga é sempre limitado, para que
// ninguém consiga prender a CPU do pod com um único request.
const (
	defaultWork = 50 * time.Millisecond
	maxWork     = 500 * time.Millisecond
)

// server guarda o estado compartilhado pelos handlers HTTP.
type server struct {
	version  string
	hostname string
	ready    atomic.Bool
}

func newServer(version, hostname string) *server {
	s := &server{version: version, hostname: hostname}
	s.ready.Store(true)
	return s
}

func (s *server) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", s.handleIndex)
	mux.HandleFunc("GET /livez", s.handleLive)
	mux.HandleFunc("GET /readyz", s.handleReady)
	mux.HandleFunc("GET /work", s.handleWork)
	return mux
}

func (s *server) handleIndex(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{
		"service":  "demo-app",
		"version":  s.version,
		"hostname": s.hostname,
	})
}

// handleLive responde 200 enquanto o processo consegue atender requests. A
// liveness não depende de nada externo: senão uma falha alheia reiniciaria
// todos os pods ao mesmo tempo.
func (s *server) handleLive(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

// handleReady passa a responder 503 assim que o desligamento começa, para o
// Service tirar o pod dos endpoints antes de as conexões serem fechadas.
func (s *server) handleReady(w http.ResponseWriter, _ *http.Request) {
	if !s.ready.Load() {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "shutting down"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ready"})
}

// handleWork consome CPU pelo tempo pedido em ?ms= — é o que permite ver o HPA
// escalar a aplicação num teste de carga.
func (s *server) handleWork(w http.ResponseWriter, r *http.Request) {
	duration := defaultWork
	if raw := r.URL.Query().Get("ms"); raw != "" {
		ms, err := strconv.Atoi(raw)
		if err != nil || ms < 1 || time.Duration(ms)*time.Millisecond > maxWork {
			writeJSON(w, http.StatusBadRequest, map[string]string{
				"error": "ms must be an integer between 1 and " + strconv.FormatInt(maxWork.Milliseconds(), 10),
			})
			return
		}
		duration = time.Duration(ms) * time.Millisecond
	}

	start := time.Now()
	sum := sha256.Sum256([]byte(s.hostname))
	iterations := 0
	for time.Since(start) < duration && r.Context().Err() == nil {
		sum = sha256.Sum256(sum[:])
		iterations++
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"iterations": iterations,
		"elapsed_ms": time.Since(start).Milliseconds(),
	})
}

func writeJSON(w http.ResponseWriter, status int, body any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(body)
}
