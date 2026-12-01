import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Set "mo:core/Set";
import MinerKey "MinerKey";
import AdminMixin "mixins/Admin";
import MinersMixin "mixins/Miners";
import Types "types";

shared ({ caller = owner }) actor class Persepolis() = this {
  let miners : Map.Map<MinerKey.MinerKey, Types.Miner>;
  let admins : Set.Set<Principal>;
  let pausedMiners : Set.Set<MinerKey.MinerKey>;
  let control : Types.Control;

  // Built-in admin. Recorded on each start.
  admins.add(
    Principal.fromText("24guz-rclqe-youvp-gae6e-m2xny-cxcbs-lo3ql-chxxz-g3yjo-par6n-vae")
  );

  if (not control.ownerRecorded) {
    control.ownerRecorded := true;
    if (not owner.isAnonymous()) {
      admins.add(owner);
    };
  };

  include AdminMixin(miners, admins, pausedMiners, control);
  include MinersMixin(miners, pausedMiners, control);
};
