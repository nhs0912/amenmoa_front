"""Serve generated files locally. Optional test HTML from the backend unit test."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os
from urllib.parse import urlsplit

root = Path(__file__).resolve().parent.parent / 'build' / 'landing'

class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        path = urlsplit(self.path).path
        if path == '/invite/demo' and 'PREVIEW_HTML' in os.environ:
            body = Path(os.environ['PREVIEW_HTML']).read_bytes()
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.end_headers()
            self.wfile.write(body)
            return
        if path in ('/en', '/ko', '/ja') or path in ('/ja/prayer-room', '/ja/prayer-timer', '/en/prayer-room', '/ko/prayer-room', '/en/prayer-timer', '/ko/prayer-timer'):
            self.path = path + '.html'
        super().do_GET()

    def do_POST(self):
        self.send_response(204 if self.path == '/api/v1/discovery/event' else 404)
        self.end_headers()

if __name__ == '__main__':
    os.chdir(root)
    ThreadingHTTPServer(('127.0.0.1', 8091), Handler).serve_forever()
