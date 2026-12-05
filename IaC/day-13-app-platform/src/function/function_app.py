"""Pathfinder document intake function (Day 13).

intake_blob_created: Event Grid trigger fired by BlobCreated events on the 'intake' container.
intake_status:       tiny HTTP route used for the unauthorized-caller failure test.
"""
import json
import logging

import azure.functions as func

app = func.FunctionApp()


@app.event_grid_trigger(arg_name="event")
def intake_blob_created(event: func.EventGridEvent) -> None:
    data = event.get_json() or {}
    # Log metadata only. Never log document contents.
    logging.info(
        "Pathfinder intake event id=%s type=%s subject=%s contentType=%s bytes=%s",
        event.id,
        event.event_type,
        event.subject,
        data.get("contentType"),
        data.get("contentLength"),
    )


@app.route(route="intake-status", methods=["GET"], auth_level=func.AuthLevel.FUNCTION)
def intake_status(req: func.HttpRequest) -> func.HttpResponse:
    return func.HttpResponse(json.dumps({"status": "ok"}), mimetype="application/json")
