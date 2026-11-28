import { withPluginApi } from "discourse/lib/plugin-api";
import RoomHashtagType from "../lib/hashtag-types/live-pro-room.js";

export default {
  name: "live-pro-hashtag-type",
  before: "hashtag-css-generator",

  initialize(owner) {
    withPluginApi((api) => {
      api.registerHashtagType("live-pro-room", new RoomHashtagType(owner));
    });
  },
};
