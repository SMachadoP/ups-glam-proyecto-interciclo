import os
bind='0.0.0.0:5000'
workers=1
threads=8
worker_class='gthread'
timeout=180
preload_app=False
accesslog='-'
errorlog='-'
