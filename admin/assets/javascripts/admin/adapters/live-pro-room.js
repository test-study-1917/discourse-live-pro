import RestAdapter from "discourse/adapters/rest";

export default class LiveRoomAdapter extends RestAdapter {
  jsonMode = true;

  basePath() {
    return "/admin/plugins/discourse-live-pro/";
  }

  pathFor(store, type, id) {
    return id === undefined
      ? "/admin/plugins/discourse-live-pro/rooms.json"
      : `/admin/plugins/discourse-live-pro/rooms/${id}.json`;
  }

  apiNameFor() {
    return "room";
  }
}
