import io

f = 'Dockerfile'
s = io.open(f, encoding='utf-8', newline='').read()
old = (" && cp /patch/nginx.cmake instrumentation/nginx/nginx.cmake \\\n"
       " && cmake -S instrumentation/nginx -B /src/otel-nginx \\\n")
sed_expr = (
    " && sed -i 's/^add_dependencies(otel_ngx_module project_nginx)"
    "/if (NOT DEFINED NGINX_SOURCE_DIR)\\n  add_dependencies(otel_ngx_module project_nginx)"
    "\\nendif()/' instrumentation/nginx/CMakeLists.txt \\\n"
)
new = (" && cp /patch/nginx.cmake instrumentation/nginx/nginx.cmake \\\n"
       + sed_expr +
       " && cmake -S instrumentation/nginx -B /src/otel-nginx \\\n")
assert old in s, 'anchor missing'
s = s.replace(old, new, 1)
io.open(f, 'w', encoding='utf-8', newline='').write(s)
print('Dockerfile patched')
