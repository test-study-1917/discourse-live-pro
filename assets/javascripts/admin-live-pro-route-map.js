export default {
  resource: "admin.adminPlugins.show",

  path: "/plugins",

  map() {
    this.route("live-pro-dashboard");
    this.route("live-pro-recordings");
    this.route(
      "live-pro-rooms",

      function () {
        this.route("new");
        this.route("edit", { path: "/:id" });
      }
    );
  },
};
