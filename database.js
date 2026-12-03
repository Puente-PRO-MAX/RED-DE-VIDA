(() => {
  const profileKey = "red-de-vida:perfil-hud:v1";
  const moodsKey = "red-de-vida:estado-hud:v1";

  async function request(path, options = {}) {
    const response = await fetch(path, {
      ...options,
      headers: {
        ...(options.body ? { "Content-Type": "application/json" } : {}),
        ...options.headers,
      },
    });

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

    await request("/api/import-legacy", {
      method: "POST",
      body: JSON.stringify({
        profile: parseLegacyObject(profileValue, "el perfil"),
        checkins: parseLegacyObject(moodsValue, "los estados de ánimo"),
      }),
    });

    try {
      if (profileValue) {
        localStorage.removeItem(profileKey);
      }
      if (moodsValue) {
        localStorage.removeItem(moodsKey);
      }
    } catch {
      throw new Error("Los datos ya se copiaron a SQLite, pero no se pudo limpiar la copia anterior del navegador.");
    }
  }

  window.redVidaDatabase = Object.freeze({
    getState: () => request("/api/state"),
    saveProfile: (profile) => request("/api/profile", {
      method: "POST",
      body: JSON.stringify({ profile }),
    }),
    saveCheckin: (day, mood) => request("/api/checkin", {
      method: "POST",
      body: JSON.stringify({ day, mood }),
    }),
    saveMeditation: (stepId, completed) => request("/api/meditation", {
      method: "POST",
      body: JSON.stringify({ stepId, completed }),
    }),
    migrateLegacyData,
  });
})();
