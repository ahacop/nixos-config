"""
title: Torrents
description: Search for torrents with Prowlarr and send them to Transmission.
version: 1.0.0
"""

import asyncio
import base64
import re
from typing import Literal

import requests
from pydantic import BaseModel, Field

CATEGORIES = {
    "any": [],
    "movie": [2000],
    "tv": [5000],
    "music": [3000],
    "audiobook": [3030],
    "book": [7000],
    "software": [4000],
}
STATES = {
    0: "paused",
    1: "waiting to check files",
    2: "checking files",
    3: "waiting to download",
    4: "downloading",
    5: "waiting to seed",
    6: "seeding",
}
LINK = re.compile(r"magnet:\?[^\s<>\"'`]+|https?://[^\s<>\"'`]+\.torrent(?:\?[^\s<>\"'`]*)?")
SESSION_HEADER = "X-Transmission-Session-Id"


def call_transmission(url, method, **arguments):
    body = {"method": method, "arguments": arguments}
    headers = {}
    for _ in range(2):
        response = requests.post(url, json=body, headers=headers, timeout=60)
        if response.status_code != 409:
            break
        headers = {SESSION_HEADER: response.headers[SESSION_HEADER]}
    response.raise_for_status()
    answer = response.json()
    if answer["result"] != "success":
        raise RuntimeError(f"Transmission refused the request: {answer['result']}")
    return answer["arguments"]


def add_torrent(url, **source):
    answer = call_transmission(url, "torrent-add", **source)
    if "torrent-duplicate" in answer:
        return f"Already in Transmission: {answer['torrent-duplicate']['name']}"
    return f"Added to Transmission: {answer['torrent-added']['name']}"


def search_prowlarr(url, api_key, query, categories):
    response = requests.get(
        f"{url}/api/v1/search",
        params={"query": query, "type": "search", "categories": categories, "limit": 100},
        headers={"X-Api-Key": api_key},
        timeout=120,
    )
    if response.status_code == 401:
        raise RuntimeError("Prowlarr refused the API key in the settings of this tool.")
    response.raise_for_status()
    found = [
        release
        for release in response.json()
        if release.get("protocol") == "torrent"
        and (release.get("magnetUrl") or release.get("downloadUrl"))
    ]
    return sorted(found, key=lambda release: release.get("seeders") or 0, reverse=True)


def torrent_source(release):
    link = release.get("magnetUrl") or release["downloadUrl"]
    if link.startswith("magnet:"):
        return {"filename": link}
    try:
        response = requests.get(link, allow_redirects=False, timeout=60)
    except requests.RequestException:
        raise RuntimeError("Prowlarr did not answer the download request.") from None
    if response.is_redirect:
        return {"filename": response.headers["Location"]}
    if response.status_code != 200:
        raise RuntimeError(f"Prowlarr could not get this torrent: HTTP status {response.status_code}.")
    return {"metainfo": base64.b64encode(response.content).decode()}


def last_user_text(messages):
    for message in reversed(messages or []):
        if message.get("role") == "user":
            content = message.get("content") or ""
            if isinstance(content, str):
                return content
            return "\n".join(part.get("text") or "" for part in content)
    return ""


class Tools:
    class Valves(BaseModel):
        prowlarr_api_key: str = Field(
            default="",
            description="The API key from Settings > General in Prowlarr",
            json_schema_extra={"input": {"type": "password"}},
        )
        prowlarr_url: str = Field(default="http://localhost:9696")
        transmission_url: str = Field(default="http://localhost:9091/transmission/rpc")
        max_results: int = Field(default=10)

    def __init__(self):
        self.valves = self.Valves()
        self.found = {}

    async def search_torrents(
        self,
        query: str,
        kind: Literal["any", "movie", "tv", "music", "audiobook", "book", "software"] = "any",
        __chat_id__: str = "",
    ) -> str:
        """
        Search for torrents by name. Returns a numbered list, with the most seeders first.
        When the user asks to get something, search, then call add_search_result with the best match.
        Prefer a title that clearly matches, many seeders, and 1080p for video.
        Ask the user only when no result clearly matches.
        :param query: A short name, with the year for a movie when it is known. For example: Night of the Living Dead 1968
        :param kind: The kind of thing to search for
        """
        if not self.valves.prowlarr_api_key:
            return "The Prowlarr API key is missing from the settings of this tool."
        found = await asyncio.to_thread(
            search_prowlarr,
            self.valves.prowlarr_url,
            self.valves.prowlarr_api_key,
            query,
            CATEGORIES[kind],
        )
        found = found[: self.valves.max_results]
        self.found[__chat_id__] = found
        if not found:
            return "No torrents found."
        return "\n".join(
            f"{number}. {release['title']} | {release['size'] / 1e9:.2f} GB"
            f" | {release.get('seeders') or 0} seeders | {release.get('indexer')}"
            for number, release in enumerate(found, 1)
        )

    async def add_search_result(self, number: int, __chat_id__: str = "") -> str:
        """
        Download one result of the last search_torrents call in this chat.
        :param number: The number of the result in the list
        """
        found = self.found.get(__chat_id__, [])
        if not 1 <= number <= len(found):
            return "There is no result with that number. Search again."
        source = await asyncio.to_thread(torrent_source, found[number - 1])
        return await asyncio.to_thread(add_torrent, self.valves.transmission_url, **source)

    async def add_pasted_links(self, __messages__: list = None) -> str:
        """
        Download every magnet link and .torrent link in the last message of the user.
        This reads the links from the message itself, so it takes no arguments.
        """
        links = LINK.findall(last_user_text(__messages__))
        if not links:
            return "The last message has no magnet link and no .torrent link."
        added = []
        for link in links:
            added.append(
                await asyncio.to_thread(add_torrent, self.valves.transmission_url, filename=link)
            )
        return "\n".join(added)

    async def list_torrents(self) -> str:
        """
        List the torrents in Transmission with their id, state and progress.
        """
        answer = await asyncio.to_thread(
            call_transmission,
            self.valves.transmission_url,
            "torrent-get",
            fields=["id", "name", "status", "percentDone", "rateDownload", "errorString"],
        )
        if not answer["torrents"]:
            return "Transmission has no torrents."
        return "\n".join(
            f"id {torrent['id']}: {torrent['name']} | {STATES.get(torrent['status'], 'unknown')}"
            f" | {torrent['percentDone']:.0%} | {torrent['rateDownload'] / 1e6:.1f} MB/s"
            + (f" | error: {torrent['errorString']}" if torrent["errorString"] else "")
            for torrent in answer["torrents"]
        )

    async def pause_torrent(self, torrent_id: int) -> str:
        """
        Pause one torrent.
        :param torrent_id: The id from list_torrents
        """
        await asyncio.to_thread(
            call_transmission, self.valves.transmission_url, "torrent-stop", ids=[torrent_id]
        )
        return f"Paused torrent {torrent_id}."

    async def resume_torrent(self, torrent_id: int) -> str:
        """
        Resume one paused torrent.
        :param torrent_id: The id from list_torrents
        """
        await asyncio.to_thread(
            call_transmission, self.valves.transmission_url, "torrent-start", ids=[torrent_id]
        )
        return f"Resumed torrent {torrent_id}."
