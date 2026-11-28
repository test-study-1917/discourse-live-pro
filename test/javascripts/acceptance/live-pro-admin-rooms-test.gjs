import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Live | Admin rooms", function (needs) {
  needs.user({ admin: true });
  needs.settings({ live_pro_enabled: true, chat_enabled: false });

  let rooms = [];

  needs.hooks.beforeEach(() => {
    rooms = [];
  });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-live-pro.json", () =>
      helper.response({
        id: "discourse-live-pro",
        name: "discourse-live-pro",
        enabled: true,
        has_settings: true,
        humanized_name: "Live Pro",
        admin_route: {
          label: "live_pro.admin.title",
          location: "discourse-live-pro",
          use_new_show_route: true,
        },
      })
    );

    server.get("/live-pro/rooms.json", () => helper.response({ rooms: [] }));

    server.get("/admin/plugins/discourse-live-pro/rooms.json", () =>
      helper.response({ rooms })
    );

    server.post("/admin/plugins/discourse-live-pro/rooms.json", (request) => {
      const room = {
        ...JSON.parse(request.requestBody).room,
        id: 42,
        member_count: 0,
        created_at: new Date().toISOString(),
      };
      rooms.push(room);
      return helper.response(201, { room });
    });
  });

  test("room name links to the edit page after creating a room", async function (assert) {
    await visit("/admin/plugins/discourse-live-pro/live-pro-rooms");
    await click(".live-pro-admin__create-btn");
    await fillIn("input[name='name']", "Lounge");
    await click(".form-kit__button.btn-primary");

    assert
      .dom(".live-pro-rooms__name-link")
      .hasAttribute("href", "/admin/plugins/discourse-live-pro/live-pro-rooms/42");
  });
});
