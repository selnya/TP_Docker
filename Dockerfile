FROM wordpress:6.8-php8.3-apache

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -f http://localhost/wp-login.php || exit 1

EXPOSE 80
