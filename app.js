const state = {
  games: [],
  filter: "all",
  query: "",
  localMode: window.location.protocol === "file:" || new URLSearchParams(window.location.search).get("local") === "1"
};
let activeGameUrl = null;
let localDatabasePromise = null;

const elements = {
  grid: document.querySelector("#gameGrid"),
  empty: document.querySelector("#emptyState"),
  emptyTitle: document.querySelector("#emptyTitle"),
  emptyCopy: document.querySelector("#emptyCopy"),
  error: document.querySelector("#libraryError"),
  result: document.querySelector("#resultsLabel"),
  modeLabel: document.querySelector("#libraryModeLabel"),
  localModeNote: document.querySelector("#localModeNote"),
  search: document.querySelector("#searchInput"),
  uploadDialog: document.querySelector("#uploadDialog"),
  uploadForm: document.querySelector("#uploadForm"),
  gameFile: document.querySelector("#gameFile"),
  fileName: document.querySelector("#fileName"),
  title: document.querySelector("#gameTitle"),
  creator: document.querySelector("#gameCreator"),
  description: document.querySelector("#gameDescription"),
  uploadDisclaimer: document.querySelector("#uploadDisclaimer"),
  uploadError: document.querySelector("#uploadError"),
  uploadSuccess: document.querySelector("#uploadSuccess"),
  submitUpload: document.querySelector("#submitUpload"),
  playDialog: document.querySelector("#playDialog"),
  playTitle: document.querySelector("#playTitle"),
  playByline: document.querySelector("#playByline"),
  gameFrame: document.querySelector("#gameFrame")
};

function formatSize(bytes) {
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024))} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

function formatDate(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "Recently added";
  return new Intl.DateTimeFormat(undefined, { month: "short", day: "numeric" }).format(date);
}

function makeElement(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function buildCard(game, index) {
  const card = makeElement("article", `game-card card-tone-${index % 4}`);
  const art = makeElement("div", "game-art");
  art.setAttribute("aria-hidden", "true");
  const artTop = makeElement("div", "game-art-top");
  const badge = makeElement("span", `game-type ${game.extension === ".html" ? "type-browser" : "type-windows"}`, game.extension === ".html" ? "BROWSER GAME" : "WINDOWS GAME");
  const icon = makeElement("span", "game-art-index", `CIT / ${String(index + 1).padStart(2, "0")}`);
  artTop.append(badge, icon);
  const illustration = makeElement("div", "game-illustration");
  illustration.append(makeElement("span", "illustration-shape shape-back"), makeElement("span", "illustration-shape shape-front"), makeElement("span", "illustration-spark", index % 2 ? "✦" : "✳"));
  const artBottom = makeElement("div", "game-art-bottom");
  artBottom.append(makeElement("span", "", game.extension === ".html" ? "PLAYABLE HERE" : "DOWNLOAD TO PLAY"), makeElement("span", "", "✳"));
  art.append(artTop, illustration, artBottom);

  const info = makeElement("div", "game-info");
  const titleRow = makeElement("div", "game-title-row");
  titleRow.append(makeElement("h3", "game-title", game.title), makeElement("span", "game-arrow", "↗"));
  const meta = makeElement("p", "game-meta", `by ${game.creator || "Anonymous creator"} · ${formatDate(game.uploadedAt)}`);
  const description = makeElement("p", "game-description", game.description || "A game made and shared by the CIT community.");
  const actions = makeElement("div", "game-actions");
  const action = makeElement("a", `button ${game.extension === ".html" ? "button-primary" : "button-outline"} game-action`);
  if (game.extension === ".html") {
    action.href = "#play";
    action.append(document.createTextNode("Play game "), makeElement("span", "", "▶"));
    action.addEventListener("click", event => {
      event.preventDefault();
      openGame(game);
    });
  } else {
    action.href = state.localMode ? "#download" : `/api/games/${encodeURIComponent(game.id)}/download`;
    action.append(document.createTextNode("Download "), makeElement("span", "", "↓"));
    if (state.localMode) {
      action.addEventListener("click", event => {
        event.preventDefault();
        downloadLocalGame(game);
      });
    }
  }
  const size = makeElement("span", "game-size", `${game.extension === ".html" ? "HTML" : "EXE"} · ${formatSize(game.size)}`);
  const removeButton = makeElement("button", "button button-outline game-remove", "Remove");
  removeButton.type = "button";
  removeButton.setAttribute("aria-label", `Remove ${game.title}`);
  removeButton.addEventListener("click", () => removeGame(game, removeButton));
  actions.append(action, size, removeButton);
  info.append(titleRow, meta, description, actions);
  card.append(art, info);
  return card;
}

function visibleGames() {
  const query = state.query.trim().toLocaleLowerCase();
  return state.games.filter(game => {
    const matchesType = state.filter === "all" || game.extension === `.${state.filter}`;
    const searchText = `${game.title} ${game.creator} ${game.description}`.toLocaleLowerCase();
    return matchesType && (!query || searchText.includes(query));
  });
}

function renderGames() {
  const games = visibleGames();
  elements.grid.replaceChildren(...games.map(buildCard));
  elements.grid.hidden = games.length === 0;
  elements.error.hidden = true;
  document.querySelector("#allCount").textContent = String(state.games.length);

  if (state.games.length === 0) {
    elements.result.textContent = "No games in the library yet";
    elements.emptyTitle.textContent = "Your arcade starts here.";
    elements.emptyCopy.textContent = "Be the first to add a game you made. Your friends will thank you.";
  } else if (games.length === 0) {
    elements.result.textContent = `No games found for “${state.query || (state.filter === "html" ? "browser games" : "Windows games")}”`;
    elements.emptyTitle.textContent = "No games found.";
    elements.emptyCopy.textContent = "Try another search or choose a different filter.";
  } else {
    elements.result.textContent = `${games.length} ${games.length === 1 ? "game" : "games"} to explore`;
  }
  elements.empty.hidden = games.length !== 0;
}

function openLocalDatabase() {
  if (!window.indexedDB) {
    return Promise.reject(new Error("This browser doesn't support local game storage. Try opening index.html in Chrome, Edge, or Firefox."));
  }
  if (!localDatabasePromise) {
    localDatabasePromise = new Promise((resolve, reject) => {
      const request = window.indexedDB.open("cit-arcade", 1);
      request.onupgradeneeded = () => {
        if (!request.result.objectStoreNames.contains("games")) {
          request.result.createObjectStore("games", { keyPath: "id" });
        }
      };
      request.onsuccess = () => {
        request.result.onversionchange = () => request.result.close();
        resolve(request.result);
      };
      request.onerror = () => reject(request.error || new Error("Couldn't open local game storage."));
      request.onblocked = () => reject(new Error("Local game storage is busy in another tab. Close other arcade tabs and try again."));
    });
  }
  return localDatabasePromise;
}

async function getLocalGames() {
  const database = await openLocalDatabase();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction("games", "readonly");
    const request = transaction.objectStore("games").getAll();
    let games = [];
    request.onsuccess = () => { games = request.result; };
    request.onerror = () => reject(request.error || new Error("Couldn't read saved games."));
    transaction.oncomplete = () => resolve(games);
    transaction.onerror = () => reject(transaction.error || new Error("Couldn't read saved games."));
    transaction.onabort = () => reject(transaction.error || new Error("Reading saved games was interrupted."));
  });
}

async function saveLocalGame(game) {
  const database = await openLocalDatabase();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction("games", "readwrite");
    transaction.objectStore("games").put(game);
    transaction.oncomplete = () => resolve();
    transaction.onerror = () => reject(transaction.error || new Error("Couldn't save the game in this browser."));
    transaction.onabort = () => reject(transaction.error || new Error("Saving the game was interrupted."));
  });
}

async function deleteLocalGame(id) {
  const database = await openLocalDatabase();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction("games", "readwrite");
    transaction.objectStore("games").delete(id);
    transaction.oncomplete = () => resolve();
    transaction.onerror = () => reject(transaction.error || new Error("Couldn't remove the game from this browser."));
    transaction.onabort = () => reject(transaction.error || new Error("Removing the game was interrupted."));
  });
}

async function getLocalGame(id) {
  const database = await openLocalDatabase();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction("games", "readonly");
    const request = transaction.objectStore("games").get(id);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error || new Error("Couldn't open the saved game."));
  });
}

async function removeGame(game, button) {
  const scope = state.localMode ? "from this browser" : "for everyone";
  if (!window.confirm(`Remove "${game.title}" ${scope}? This cannot be undone.`)) return;

  button.disabled = true;
  try {
    if (state.localMode) {
      await deleteLocalGame(game.id);
    } else {
      const response = await fetch(`/api/games/${encodeURIComponent(game.id)}`, {
        method: "DELETE",
        headers: { Accept: "application/json" }
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || "The game could not be removed.");
    }
    await loadGames();
  } catch (error) {
    console.error("Could not remove the game:", error);
    window.alert(error.message || "The game could not be removed. Try again.");
    button.disabled = false;
  }
}

async function loadGames() {
  elements.modeLabel.textContent = state.localMode ? "LOCAL BROWSER LIBRARY" : "COMMUNITY LIBRARY";
  elements.localModeNote.hidden = !state.localMode;
  elements.error.hidden = true;
  elements.result.innerHTML = 'Loading the library<span class="loading-dots">...</span>';
  try {
    if (state.localMode) {
      state.games = await getLocalGames();
      renderGames();
      return;
    }
    const response = await fetch("/api/games", { headers: { Accept: "application/json" } });
    if (!response.ok) throw new Error("The library request failed.");
    const result = await response.json();
    if (!result || !Array.isArray(result.games)) throw new Error("The library response was invalid.");
    state.games = result.games;
    renderGames();
  } catch (error) {
    console.error("Could not load the game library:", error);
    elements.grid.hidden = true;
    elements.empty.hidden = true;
    elements.error.hidden = false;
    if (state.localMode) {
      elements.error.querySelector("p").textContent = error.message || "Couldn't open local browser storage.";
    }
    elements.result.textContent = "The library is unavailable";
  }
}

function openUpload() {
  elements.uploadError.hidden = true;
  elements.uploadSuccess.hidden = true;
  elements.uploadDisclaimer.textContent = state.localMode
    ? "Saved only in this browser. Browser storage space is limited; keep a backup of your game files."
    : "Uploads are visible to everyone who can reach this site. Only share games you trust.";
  elements.uploadDialog.showModal();
  window.setTimeout(() => elements.title.focus(), 50);
}

async function openGame(game) {
  elements.playTitle.textContent = game.title;
  elements.playByline.textContent = `Made by ${game.creator || "Anonymous creator"} · sandboxed browser game`;
  try {
    if (state.localMode) {
      const savedGame = await getLocalGame(game.id);
      if (!savedGame || !savedGame.file) throw new Error("This saved game file could not be found.");
      activeGameUrl = URL.createObjectURL(new Blob([savedGame.file], { type: "text/html" }));
      elements.gameFrame.src = activeGameUrl;
    } else {
      elements.gameFrame.src = `/api/games/${encodeURIComponent(game.id)}/play`;
    }
  } catch (error) {
    console.error("Could not open the game:", error);
    showUploadError(error.message || "Couldn't open this game.");
    return;
  }
  elements.playDialog.showModal();
}

async function downloadLocalGame(game) {
  try {
    const savedGame = await getLocalGame(game.id);
    if (!savedGame || !savedGame.file) throw new Error("This saved game file could not be found.");
    const safeTitle = game.title.replace(/[\\/:*?"<>|\u0000-\u001f\u007f]/g, "_").replace(/[ .]+$/g, "") || "game";
    const downloadUrl = URL.createObjectURL(savedGame.file);
    const link = document.createElement("a");
    link.href = downloadUrl;
    link.download = `${safeTitle}.exe`;
    document.body.append(link);
    link.click();
    link.remove();
    window.setTimeout(() => URL.revokeObjectURL(downloadUrl), 1000);
  } catch (error) {
    console.error("Could not download the local game:", error);
    showUploadError(error.message || "Couldn't download this game.");
  }
}

function closeGame() {
  elements.gameFrame.src = "about:blank";
  elements.playDialog.close();
  if (activeGameUrl) {
    URL.revokeObjectURL(activeGameUrl);
    activeGameUrl = null;
  }
}

function showUploadError(message) {
  elements.uploadSuccess.hidden = true;
  elements.uploadError.textContent = message;
  elements.uploadError.hidden = false;
}

document.querySelectorAll("#uploadButton, #heroUploadButton, #emptyUploadButton, #bannerUploadButton").forEach(button => button.addEventListener("click", openUpload));
document.querySelector("#closeUpload").addEventListener("click", () => elements.uploadDialog.close());
document.querySelector("#closePlay").addEventListener("click", closeGame);
document.querySelector("#retryButton").addEventListener("click", loadGames);

document.querySelectorAll(".filter-button").forEach(button => {
  button.addEventListener("click", () => {
    state.filter = button.dataset.filter;
    document.querySelectorAll(".filter-button").forEach(item => item.classList.toggle("is-active", item === button));
    renderGames();
  });
});

elements.search.addEventListener("input", () => {
  state.query = elements.search.value;
  renderGames();
});

elements.search.addEventListener("keydown", event => {
  if (event.key === "Escape") {
    elements.search.value = "";
    state.query = "";
    renderGames();
  }
});

document.addEventListener("keydown", event => {
  if (event.key === "/" && !event.ctrlKey && !event.metaKey && !["INPUT", "TEXTAREA"].includes(document.activeElement.tagName)) {
    event.preventDefault();
    elements.search.focus();
  }
});

elements.gameFile.addEventListener("change", () => {
  const file = elements.gameFile.files[0];
  if (!file) {
    elements.fileName.textContent = "Choose your game file";
    return;
  }
  elements.fileName.textContent = file.name;
  const extension = file.name.toLowerCase().split(".").pop();
  if (!["html", "exe"].includes(extension)) {
    elements.gameFile.value = "";
    elements.fileName.textContent = "Choose your game file";
    showUploadError("Choose a single .html or .exe game file.");
    return;
  }
  elements.uploadError.hidden = true;
  if (!elements.title.value.trim()) {
    elements.title.value = file.name.replace(/\.[^.]+$/, "").slice(0, 80);
  }
});

elements.uploadForm.addEventListener("submit", async event => {
  event.preventDefault();
  const file = elements.gameFile.files[0];
  if (!file) {
    showUploadError("Choose an .html or .exe game file first.");
    return;
  }
  elements.uploadError.hidden = true;
  elements.uploadSuccess.hidden = true;
  elements.submitUpload.disabled = true;
  elements.submitUpload.textContent = "Uploading your game...";
  try {
    if (state.localMode) {
      const id = window.crypto && typeof window.crypto.randomUUID === "function"
        ? window.crypto.randomUUID()
        : `${Date.now()}-${Math.random().toString(16).slice(2)}`;
      await saveLocalGame({
        id,
        title: elements.title.value.trim(),
        creator: elements.creator.value.trim() || "Anonymous creator",
        description: elements.description.value.trim(),
        extension: `.${file.name.toLowerCase().split(".").pop()}`,
        size: file.size,
        uploadedAt: new Date().toISOString(),
        file
      });
    } else {
      const uploadUrl = new URL("/api/games", window.location.origin);
      uploadUrl.searchParams.set("fileName", file.name);
      uploadUrl.searchParams.set("title", elements.title.value.trim());
      uploadUrl.searchParams.set("creator", elements.creator.value.trim());
      uploadUrl.searchParams.set("description", elements.description.value.trim());
      const response = await fetch(uploadUrl, {
        method: "POST",
        headers: { "Content-Type": "application/octet-stream", Accept: "application/json" },
        body: file
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || "The game could not be uploaded.");
    }
    elements.uploadSuccess.textContent = "Your game is in the arcade. Nice work!";
    elements.uploadSuccess.hidden = false;
    elements.uploadForm.reset();
    elements.fileName.textContent = "Choose your game file";
    state.filter = "all";
    state.query = "";
    elements.search.value = "";
    document.querySelectorAll(".filter-button").forEach(button => button.classList.toggle("is-active", button.dataset.filter === "all"));
    await loadGames();
    window.setTimeout(() => elements.uploadDialog.close(), 900);
  } catch (error) {
    console.error("Could not upload the game:", error);
    showUploadError(error.message || "The upload failed. Try again.");
  } finally {
    elements.submitUpload.disabled = false;
    elements.submitUpload.innerHTML = 'Add to the arcade <span aria-hidden="true">↗</span>';
  }
});

elements.playDialog.addEventListener("close", () => {
  elements.gameFrame.src = "about:blank";
  if (activeGameUrl) {
    URL.revokeObjectURL(activeGameUrl);
    activeGameUrl = null;
  }
});

loadGames();
