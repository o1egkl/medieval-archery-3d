(() => {
	const loader = document.getElementById("loader");
	const phase = document.getElementById("phase");
	const progress = document.getElementById("progress");
	const retry = document.getElementById("retry");
	const canvas = document.getElementById("canvas");
	const ru = /^ru\b/i.test(navigator.language || "");
	const copy = ru ? {
		load: "Загрузка файлов игры…", start: "Запуск игры…",
		error: "Не удалось запустить игру.", graphics: "Для игры нужен браузер с WebGL 2.",
		retry: "Повторить", progress: "Ход загрузки игры"
	} : {
		load: "Loading game files…", start: "Starting the game…",
		error: "The game couldn’t start.", graphics: "This game requires WebGL 2.",
		retry: "Retry", progress: "Game loading progress"
	};
	document.documentElement.lang = ru ? "ru" : "en";
	phase.textContent = copy.load;
	retry.textContent = copy.retry;
	progress.setAttribute("aria-label", copy.progress);
	retry.addEventListener("click", () => location.reload());
	canvas.addEventListener("contextmenu", event => event.preventDefault());

	const fail = (message, error) => {
		phase.textContent = message;
		progress.hidden = true;
		retry.hidden = false;
		console.error("Medieval Archery startup:", error);
	};

	(async () => {
		if (typeof Engine === "undefined") {
			throw new Error("Engine script failed to load.");
		}
		if (!Engine.isWebGLAvailable(2)) {
			fail(copy.graphics, "WebGL 2 not available");
			return;
		}
		const config = JSON.parse(document.getElementById("godot-config").content.textContent);
		const engine = new Engine(config);
		await engine.startGame({
			onProgress(current, total) {
				if (total <= 0) return;
				if (current >= total) {
					phase.textContent = copy.start;
					progress.removeAttribute("value");
				} else {
					progress.value = (100 * current) / total;
				}
			}
		});
		loader.hidden = true;
	})().catch(error => fail(copy.error, error));
})();
