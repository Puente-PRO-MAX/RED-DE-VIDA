(() => {
  const profileKey = "red-de-vida:perfil-hud:v1";
  const moodsKey = "red-de-vida:estado-hud:v1";
  const browserStateKey = "red-de-vida:state:v1";
  const browserStorageMode = window.location.hostname.endsWith(".github.io");

  function isRecord(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
  }

  function readBrowserState() {
    let value;
    try {
      value = localStorage.getItem(browserStateKey);
    } catch {
      throw new Error("No se pudieron leer los datos guardados en este navegador.");
    }

    if (!value) {
      return {
        profile: { avatar: "", name: "", description: "" },
        checkins: {},
        meditation: {},
      };
    }

    let state;
    try {
      state = JSON.parse(value);
    } catch {
      throw new Error("Los datos guardados en este navegador tienen un formato inválido.");
    }
    if (
      !isRecord(state) ||
      !isRecord(state.profile) ||
      !isRecord(state.checkins) ||
      !isRecord(state.meditation) ||
      ["avatar", "name", "description"].some(
        (key) => typeof state.profile[key] !== "string"
      )
    ) {
      throw new Error("Los datos guardados en este navegador tienen un formato inválido.");
    }
    return state;
  }

  function writeBrowserState(state) {
    try {
      localStorage.setItem(browserStateKey, JSON.stringify(state));
    } catch {
      throw new Error("No se pudieron guardar los datos en este navegador.");
    }
  }

  async function request(path, options = {}) {
    let response;
    try {
      response = await fetch(path, {
        ...options,
        headers: {
          ...(options.body ? { "Content-Type": "application/json" } : {}),
          ...options.headers,
        },
      });
    } catch (error) {
      if (error instanceof TypeError) {
        throw new Error(
          "No se pudo conectar con Flask. Iniciá el sitio con F5 y comprobá la configuración de MySQL."
        );
      }
      throw error;
    }

    let result;
    try {
      result = await response.json();
    } catch {
      throw new Error("El servidor devolvió una respuesta inválida.");
    }

    if (!response.ok) {
      throw new Error(result.error || "No se pudo guardar la información.");
    }
    return result;
  }

  function parseLegacyObject(value, label) {
    if (!value) {
      return null;
    }
    let parsed;
    try {
      parsed = JSON.parse(value);
    } catch {
      throw new Error(`No se pudieron leer los datos anteriores de ${label}.`);
    }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      throw new Error(`Los datos anteriores de ${label} tienen un formato inválido.`);
    }
    return parsed;
  }

  function normalizeMood(mood) {
    const normalized = mood === "triste" ? "bajon" : mood;
    if (!["agotado", "bajon", "neutral", "bien", "feliz", "ansioso"].includes(normalized)) {
      throw new Error("El estado de ánimo no es válido.");
    }
    return normalized;
  }

  function migrateLegacyDataToBrowser(profileValue, moodsValue) {
    const legacyProfile = parseLegacyObject(profileValue, "el perfil");
    const legacyCheckins = parseLegacyObject(moodsValue, "los estados de ánimo");
    const state = readBrowserState();

    if (
      legacyProfile &&
      !state.profile.avatar &&
      !state.profile.name &&
      !state.profile.description
    ) {
      state.profile = {
        avatar: typeof legacyProfile.avatar === "string" ? legacyProfile.avatar.slice(0, 4) : "",
        name: typeof legacyProfile.name === "string" ? legacyProfile.name.slice(0, 60) : "",
        description:
          typeof legacyProfile.description === "string"
            ? legacyProfile.description.slice(0, 180)
            : "",
      };
    }
    if (legacyCheckins) {
      Object.entries(legacyCheckins).forEach(([day, mood]) => {
        if (!Object.prototype.hasOwnProperty.call(state.checkins, day)) {
          state.checkins[day] = normalizeMood(mood);
        }
      });
    }
    writeBrowserState(state);
  }

  function removeLegacyData(profileValue, moodsValue) {
    try {
      if (profileValue) {
        localStorage.removeItem(profileKey);
      }
      if (moodsValue) {
        localStorage.removeItem(moodsKey);
      }
    } catch {
      throw new Error("Los datos ya se copiaron, pero no se pudo limpiar la copia anterior del navegador.");
    }
  }

  function saveBrowserProfile(profile) {
    if (
      !isRecord(profile) ||
      typeof profile.avatar !== "string" ||
      typeof profile.name !== "string" ||
      typeof profile.description !== "string"
    ) {
      throw new Error("Los datos del perfil no son válidos.");
    }
    const normalized = {
      avatar: profile.avatar.trim(),
      name: profile.name.trim(),
      description: profile.description.trim(),
    };
    if (
      normalized.avatar.length > 4 ||
      normalized.name.length > 60 ||
      normalized.description.length > 180
    ) {
      throw new Error("Los datos del perfil superan el largo permitido.");
    }
    const state = readBrowserState();
    state.profile = normalized;
    writeBrowserState(state);
    return { ok: true };
  }

  function saveBrowserCheckin(day, mood) {
    if (typeof day !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(day)) {
      throw new Error("La fecha no es válida.");
    }
    const parsedDay = new Date(`${day}T00:00:00.000Z`);
    if (Number.isNaN(parsedDay.getTime()) || parsedDay.toISOString().slice(0, 10) !== day) {
      throw new Error("La fecha no es válida.");
    }
    const state = readBrowserState();
    state.checkins[day] = normalizeMood(mood);
    writeBrowserState(state);
    return { ok: true };
  }

  function saveBrowserMeditation(stepId, completed) {
    if (!["o1", "o2", "o3"].includes(stepId) || typeof completed !== "boolean") {
      throw new Error("La opción de meditación no es válida.");
    }
    const state = readBrowserState();
    state.meditation[stepId] = completed;
    writeBrowserState(state);
    return { ok: true };
  }

  async function migrateLegacyData() {
    let profileValue;
    let moodsValue;
    try {
      profileValue = localStorage.getItem(profileKey);
      moodsValue = localStorage.getItem(moodsKey);
    } catch {
      throw new Error("No se pudieron leer los datos guardados anteriormente en este navegador.");
    }
    if (!profileValue && !moodsValue) {
      return;
    }

    if (browserStorageMode) {
      migrateLegacyDataToBrowser(profileValue, moodsValue);
      removeLegacyData(profileValue, moodsValue);
      return;
    }

    await request("/api/import-legacy", {
      method: "POST",
      body: JSON.stringify({
        profile: parseLegacyObject(profileValue, "el perfil"),
        checkins: parseLegacyObject(moodsValue, "los estados de ánimo"),
      }),
    });
    removeLegacyData(profileValue, moodsValue);
  }

  window.redVidaDatabase = Object.freeze({
    usesBrowserStorage: browserStorageMode,
    getState: () => browserStorageMode ? Promise.resolve(readBrowserState()) : request("/api/state"),
    saveProfile: (profile) => browserStorageMode
      ? Promise.resolve(saveBrowserProfile(profile))
      : request("/api/profile", {
        method: "POST",
        body: JSON.stringify({ profile }),
      }),
    saveCheckin: (day, mood) => browserStorageMode
      ? Promise.resolve(saveBrowserCheckin(day, mood))
      : request("/api/checkin", {
        method: "POST",
        body: JSON.stringify({ day, mood }),
      }),
    saveMeditation: (stepId, completed) => browserStorageMode
      ? Promise.resolve(saveBrowserMeditation(stepId, completed))
      : request("/api/meditation", {
        method: "POST",
        body: JSON.stringify({ stepId, completed }),
      }),
    migrateLegacyData,
  });
})();
