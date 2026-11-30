"""Página «Hola mundo» de una función lab-* (Function URL, formato de carga v2)."""


def handler(event, context):
    return {
        "statusCode": 200,
        "headers": {"content-type": "text/html; charset=utf-8", "cache-control": "no-store"},
        "body": "<!doctype html><html lang=\"es\"><meta charset=\"utf-8\"><title>Hola mundo</title><h1>Hola mundo</h1></html>",
    }
