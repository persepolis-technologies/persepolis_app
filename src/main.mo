import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Queue "mo:core/Queue";
import Set "mo:core/Set";
import MinerKey "MinerKey";
import AdminMixin "mixins/Admin";
import MinersMixin "mixins/Miners";
import RemoteMixin "mixins/Remote";
import Types "types";

shared ({ caller = owner }) actor class Persepolis() = this {
  let miners : Map.Map<MinerKey.MinerKey, Types.Miner>;
  let admins : Set.Set<Principal>;
  let pausedMiners : Set.Set<MinerKey.MinerKey>;
  let control : Types.Control;
  let auditLog : Queue.Queue<Types.AuditEntry>;
  let blocks : Map.Map<Nat, Types.FoundBlock>;
  let controllers : Map.Map<Principal, [Principal]>;
  let intents : Map.Map<MinerKey.MinerKey, Types.Intent>;
  let remote : Types.Remote;

  // Built-in admin. Recorded on each start.
  admins.add(
    Principal.fromText("24guz-rclqe-youvp-gae6e-m2xny-cxcbs-lo3ql-chxxz-g3yjo-par6n-vae")
  );

  if (not control.ownerRecorded) {
    control.ownerRecorded := true;
    if (not owner.isAnonymous()) {
      admins.add(owner);
      control.owner := ?owner;
    };
  };

  include AdminMixin(miners, admins, pausedMiners, control, auditLog);
  include MinersMixin(miners, pausedMiners, control, blocks);
  include RemoteMixin(miners, controllers, intents, remote);
};
