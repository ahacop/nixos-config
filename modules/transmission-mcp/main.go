package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"os"
	"slices"
)

const defaultURL = "http://living-room:9091/transmission/rpc"

var protocolVersions = []string{"2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"}

type object = map[string]any

type request struct {
	ID     json.RawMessage `json:"id"`
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
}

type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

type response struct {
	Version string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id"`
	Result  any             `json:"result,omitempty"`
	Error   *rpcError       `json:"error,omitempty"`
}

type arguments struct {
	State       string `json:"state"`
	Link        string `json:"link"`
	Paused      bool   `json:"paused"`
	IDs         []int  `json:"ids"`
	DeleteFiles bool   `json:"delete_files"`
}

func tool(name, description string, annotations, properties object, required ...string) object {
	if required == nil {
		required = []string{}
	}
	return object{
		"name":        name,
		"description": description,
		"annotations": annotations,
		"inputSchema": object{
			"type":                 "object",
			"properties":           properties,
			"required":             required,
			"additionalProperties": false,
		},
	}
}

var ids = object{
	"type":        "array",
	"items":       object{"type": "integer"},
	"minItems":    1,
	"description": "The ids from list_torrents",
}

var tools = []object{
	tool("list_torrents",
		"List the torrents in Transmission with their id, state, progress, speed, ratio and download directory.",
		object{"readOnlyHint": true},
		object{"state": object{
			"type":        "string",
			"enum":        []string{"all", "downloading", "seeding", "paused"},
			"description": "Show only the torrents in this state. The default is all.",
		}}),
	tool("add_torrent",
		"Add a torrent to Transmission from a magnet link or from the URL of a .torrent file.",
		object{"destructiveHint": false},
		object{
			"link":   object{"type": "string", "description": "A magnet link or an http(s) URL"},
			"paused": object{"type": "boolean", "description": "Add the torrent without starting it. The default is false."},
		}, "link"),
	tool("pause_torrents", "Pause torrents.",
		object{"destructiveHint": false, "idempotentHint": true}, object{"ids": ids}, "ids"),
	tool("resume_torrents", "Resume paused torrents.",
		object{"destructiveHint": false, "idempotentHint": true}, object{"ids": ids}, "ids"),
	tool("remove_torrents",
		"Remove torrents from Transmission. The downloaded files stay on the disk unless delete_files is true.",
		object{"destructiveHint": true},
		object{
			"ids": ids,
			"delete_files": object{
				"type":        "boolean",
				"description": "Also delete the downloaded files, which cannot be recovered. Set it only when the user asks to delete the files. The default is false.",
			},
		}, "ids"),
}

func (c *client) run(name string, a arguments) (string, error) {
	switch name {
	case "list_torrents":
		return c.list(a.State)
	case "add_torrent":
		return c.add(a.Link, a.Paused)
	case "pause_torrents":
		return c.change("torrent-stop", "Paused:", a.IDs, nil)
	case "resume_torrents":
		return c.change("torrent-start", "Resumed:", a.IDs, nil)
	case "remove_torrents":
		done := "Removed, and kept the files:"
		if a.DeleteFiles {
			done = "Removed, and deleted the files:"
		}
		return c.change("torrent-remove", done, a.IDs, object{"delete-local-data": a.DeleteFiles})
	}
	return "", fmt.Errorf("there is no tool %q", name)
}

func (c *client) callTool(params json.RawMessage) any {
	var call struct {
		Name      string          `json:"name"`
		Arguments json.RawMessage `json:"arguments"`
	}
	var a arguments
	err := json.Unmarshal(params, &call)
	if err == nil && len(call.Arguments) > 0 {
		decoder := json.NewDecoder(bytes.NewReader(call.Arguments))
		decoder.DisallowUnknownFields()
		err = decoder.Decode(&a)
	}
	var text string
	if err == nil {
		text, err = c.run(call.Name, a)
	}
	if err != nil {
		text = err.Error()
	}
	return object{
		"content": []object{{"type": "text", "text": text}},
		"isError": err != nil,
	}
}

func initialize(params json.RawMessage) any {
	var asked struct {
		ProtocolVersion string `json:"protocolVersion"`
	}
	version := protocolVersions[0]
	if json.Unmarshal(params, &asked) == nil && slices.Contains(protocolVersions, asked.ProtocolVersion) {
		version = asked.ProtocolVersion
	}
	return object{
		"protocolVersion": version,
		"capabilities":    object{"tools": object{}},
		"serverInfo":      object{"name": "transmission", "version": "1.0.0"},
	}
}

func (c *client) answer(r request) response {
	reply := response{Version: "2.0", ID: r.ID}
	switch r.Method {
	case "initialize":
		reply.Result = initialize(r.Params)
	case "ping":
		reply.Result = object{}
	case "tools/list":
		reply.Result = object{"tools": tools}
	case "tools/call":
		reply.Result = c.callTool(r.Params)
	default:
		reply.Error = &rpcError{Code: -32601, Message: "method not found: " + r.Method}
	}
	return reply
}

func main() {
	url := os.Getenv("TRANSMISSION_RPC_URL")
	if url == "" {
		url = defaultURL
	}
	c := newClient(url)
	input := json.NewDecoder(os.Stdin)
	output := json.NewEncoder(os.Stdout)
	output.SetEscapeHTML(false)
	for {
		var r request
		err := input.Decode(&r)
		if errors.Is(err, io.EOF) {
			return
		}
		if err != nil {
			log.Fatal(err)
		}
		if r.ID == nil {
			continue
		}
		if err := output.Encode(c.answer(r)); err != nil {
			log.Fatal(err)
		}
	}
}
