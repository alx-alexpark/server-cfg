// Passes a camera's live picture on. One side sends JPEGs with POST /push, as
// ffmpeg's mpjpeg format; everyone who opens GET /live gets the newest ones as MJPEG,
// which browsers show in an <img>. Only the last picture is kept, and only in memory.
package main

import (
	"fmt"
	"io"
	"log"
	"mime/multipart"
	"net/http"
	"os"
	"sync"
	"time"
)

const (
	maxPicture = 4 << 20
	// With no new picture for this long, the feed counts as down
	stale = 10 * time.Second
)

type feed struct {
	mu      sync.Mutex
	picture []byte
	taken   time.Time
	next    chan struct{} // closed when a new picture arrives
}

func (f *feed) set(picture []byte) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.picture, f.taken = picture, time.Now()
	close(f.next)
	f.next = make(chan struct{})
}

func (f *feed) get() (picture []byte, fresh bool, next <-chan struct{}) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.picture, f.picture != nil && time.Since(f.taken) < stale, f.next
}

func (f *feed) push(w http.ResponseWriter, r *http.Request) {
	conn := http.NewResponseController(w)
	pictures := multipart.NewReader(r.Body, "ffmpeg")
	for {
		conn.SetReadDeadline(time.Now().Add(stale))
		part, err := pictures.NextPart()
		if err != nil {
			log.Printf("the camera's side stopped sending: %v", err)
			return
		}
		picture, err := io.ReadAll(io.LimitReader(part, maxPicture+1))
		if err != nil || len(picture) > maxPicture || http.DetectContentType(picture) != "image/jpeg" {
			http.Error(w, "not a JPEG", http.StatusBadRequest)
			return
		}
		f.set(picture)
	}
}

func (f *feed) live(w http.ResponseWriter, r *http.Request) {
	picture, fresh, next := f.get()
	if !fresh {
		http.Error(w, "no picture from the camera", http.StatusServiceUnavailable)
		return
	}
	conn := http.NewResponseController(w)
	w.Header().Set("Content-Type", "multipart/x-mixed-replace; boundary=picture")
	w.Header().Set("Cache-Control", "no-store")
	for {
		conn.SetWriteDeadline(time.Now().Add(stale))
		fmt.Fprintf(w, "--picture\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\n\r\n", len(picture))
		w.Write(picture)
		if _, err := io.WriteString(w, "\r\n"); err != nil {
			return
		}
		if err := conn.Flush(); err != nil {
			return
		}
		select {
		case <-next:
			picture, _, next = f.get()
		case <-time.After(stale):
			return
		case <-r.Context().Done():
			return
		}
	}
}

func main() {
	f := &feed{next: make(chan struct{})}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /push", f.push)
	mux.HandleFunc("GET /live", f.live)
	server := &http.Server{Addr: os.Args[1], Handler: mux, ReadHeaderTimeout: stale}
	log.Fatal(server.ListenAndServe())
}
