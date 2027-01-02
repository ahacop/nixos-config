package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"time"
)

const sessionHeader = "X-Transmission-Session-Id"

var states = []string{
	"paused",
	"waiting to check files",
	"checking files",
	"waiting to download",
	"downloading",
	"waiting to seed",
	"seeding",
}

type torrent struct {
	ID           int     `json:"id"`
	Name         string  `json:"name"`
	Status       int     `json:"status"`
	PercentDone  float64 `json:"percentDone"`
	TotalSize    float64 `json:"totalSize"`
	RateDownload float64 `json:"rateDownload"`
	RateUpload   float64 `json:"rateUpload"`
	UploadRatio  float64 `json:"uploadRatio"`
	ETA          int     `json:"eta"`
	DownloadDir  string  `json:"downloadDir"`
	ErrorString  string  `json:"errorString"`
}

var torrentFields = []string{
	"id", "name", "status", "percentDone", "totalSize", "rateDownload",
	"rateUpload", "uploadRatio", "eta", "downloadDir", "errorString",
}

func (t torrent) state() string {
	if t.Status < 0 || t.Status >= len(states) {
		return "unknown"
	}
	return states[t.Status]
}

func (t torrent) String() string {
	parts := []string{
		fmt.Sprintf("id %d: %s", t.ID, t.Name),
		t.state(),
		fmt.Sprintf("%.0f%% of %.2f GB", t.PercentDone*100, t.TotalSize/1e9),
		fmt.Sprintf("down %.1f MB/s", t.RateDownload/1e6),
		fmt.Sprintf("up %.1f MB/s", t.RateUpload/1e6),
		fmt.Sprintf("ratio %.2f", max(t.UploadRatio, 0)),
	}
	if t.ETA >= 0 {
		parts = append(parts, fmt.Sprintf("%d min left", t.ETA/60))
	}
	parts = append(parts, "in "+t.DownloadDir)
	if t.ErrorString != "" {
		parts = append(parts, "error: "+t.ErrorString)
	}
	return strings.Join(parts, " | ")
}

type client struct {
	url     string
	session string
	http    http.Client
}

func newClient(url string) *client {
	return &client{url: url, http: http.Client{Timeout: 30 * time.Second}}
}

func (c *client) post(body []byte) (*http.Response, error) {
	request, err := http.NewRequest(http.MethodPost, c.url, bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	request.Header.Set("Content-Type", "application/json")
	request.Header.Set(sessionHeader, c.session)
	return c.http.Do(request)
}

func (c *client) call(method string, arguments map[string]any, result any) error {
	body, err := json.Marshal(map[string]any{"method": method, "arguments": arguments})
	if err != nil {
		return err
	}
	response, err := c.post(body)
	if err == nil && response.StatusCode == http.StatusConflict {
		response.Body.Close()
		c.session = response.Header.Get(sessionHeader)
		response, err = c.post(body)
	}
	if err != nil {
		return fmt.Errorf("cannot reach Transmission: %w", err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("Transmission at %s answered %s", c.url, response.Status)
	}
	var answer struct {
		Result    string          `json:"result"`
		Arguments json.RawMessage `json:"arguments"`
	}
	if err := json.NewDecoder(response.Body).Decode(&answer); err != nil {
		return fmt.Errorf("cannot read the answer of Transmission: %w", err)
	}
	if answer.Result != "success" {
		return fmt.Errorf("Transmission refused the request: %s", answer.Result)
	}
	if result == nil {
		return nil
	}
	return json.Unmarshal(answer.Arguments, result)
}

func (c *client) get(arguments map[string]any) ([]torrent, error) {
	var answer struct {
		Torrents []torrent `json:"torrents"`
	}
	err := c.call("torrent-get", arguments, &answer)
	return answer.Torrents, err
}

func (c *client) list(state string) (string, error) {
	torrents, err := c.get(map[string]any{"fields": torrentFields})
	if err != nil {
		return "", err
	}
	var lines []string
	for _, t := range torrents {
		if state == "" || state == "all" || state == t.state() {
			lines = append(lines, t.String())
		}
	}
	if len(lines) == 0 {
		return "No torrents.", nil
	}
	return strings.Join(lines, "\n"), nil
}

func (c *client) add(link string, paused bool) (string, error) {
	isLink := func(prefix string) bool { return strings.HasPrefix(link, prefix) }
	if !slices.ContainsFunc([]string{"magnet:?", "http://", "https://"}, isLink) {
		return "", errors.New("the link must be a magnet link or an http(s) URL")
	}
	var answer struct {
		Added     *torrent `json:"torrent-added"`
		Duplicate *torrent `json:"torrent-duplicate"`
	}
	err := c.call("torrent-add", map[string]any{"filename": link, "paused": paused}, &answer)
	switch {
	case err != nil:
		return "", err
	case answer.Duplicate != nil:
		return fmt.Sprintf("Already in Transmission, id %d: %s", answer.Duplicate.ID, answer.Duplicate.Name), nil
	case answer.Added != nil:
		return fmt.Sprintf("Added, id %d: %s", answer.Added.ID, answer.Added.Name), nil
	}
	return "", errors.New("Transmission did not say which torrent it added")
}

func (c *client) change(method, done string, ids []int, extra map[string]any) (string, error) {
	if len(ids) == 0 {
		return "", errors.New("give at least one torrent id")
	}
	torrents, err := c.get(map[string]any{"ids": ids, "fields": []string{"id", "name"}})
	if err != nil {
		return "", err
	}
	lines := []string{done}
	for _, id := range ids {
		i := slices.IndexFunc(torrents, func(t torrent) bool { return t.ID == id })
		if i < 0 {
			return "", fmt.Errorf("no torrent has the id %d, so nothing was changed", id)
		}
		lines = append(lines, fmt.Sprintf("id %d: %s", id, torrents[i].Name))
	}
	arguments := map[string]any{"ids": ids}
	for key, value := range extra {
		arguments[key] = value
	}
	if err := c.call(method, arguments, nil); err != nil {
		return "", err
	}
	return strings.Join(lines, "\n"), nil
}
