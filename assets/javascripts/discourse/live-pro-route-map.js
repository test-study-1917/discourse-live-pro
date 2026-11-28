export default function () {
  this.route("live-pro-room", { path: "/live-pro/r/:slug" });
  this.route("live-pro-room-invite", {
    path: "/live-pro/r/:slug/invited-by/:username",
  });
}
