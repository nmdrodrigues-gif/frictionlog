/// State machine for the delivery order lifecycle.
///
/// States and allowed transitions:
///
///   WAITING → ORDER_ASSIGNED
///   ORDER_ASSIGNED → ARRIVAL_PICKUP
///   ARRIVAL_PICKUP → ORDER_COLLECTED
///   ORDER_COLLECTED → ARRIVAL_DELIVERY
///   ARRIVAL_DELIVERY → DELIVERY_COMPLETE
///   DELIVERY_COMPLETE → REPOSITIONING
///   REPOSITIONING → WAITING        (chegada ao ponto de espera — ends order)
///   REPOSITIONING → ORDER_ASSIGNED  (novo pedido — ends order, starts new one)
///   REPOSITIONING → SHIFT_END       (terminar turno)
///
/// The END_SHIFT action is also always available from the top-right button.

enum OrderState {
  waiting,
  orderAssigned,
  arrivalPickup,
  orderCollected,
  arrivalDelivery,
  deliveryComplete,
  repositioning,
}

/// Describes an action that transitions the state machine forward.
class StateAction {
  /// Button label shown to the user.
  final String label;

  /// The state this action transitions to.
  final OrderState? nextState;

  /// True when this action ends the current order (and possibly starts a new one).
  final bool endsOrder;

  /// True when this action starts a new order immediately after ending the current one.
  final bool startsNewOrder;

  /// True when this action terminates the entire shift.
  final bool endsShift;

  const StateAction({
    required this.label,
    this.nextState,
    this.endsOrder = false,
    this.startsNewOrder = false,
    this.endsShift = false,
  });
}

class OrderStateMachine {
  OrderState _current;

  OrderStateMachine({OrderState initial = OrderState.waiting})
      : _current = initial;

  OrderState get current => _current;

  /// Human-readable label for the current state (Portuguese).
  String get currentLabel => labelFor(_current);

  static String labelFor(OrderState state) {
    switch (state) {
      case OrderState.waiting:
        return 'À espera';
      case OrderState.orderAssigned:
        return 'Pedido atribuído';
      case OrderState.arrivalPickup:
        return 'Chegada à recolha';
      case OrderState.orderCollected:
        return 'Pedido recolhido';
      case OrderState.arrivalDelivery:
        return 'Chegada à entrega';
      case OrderState.deliveryComplete:
        return 'Entrega concluída';
      case OrderState.repositioning:
        return 'Reposicionamento';
    }
  }

  /// Returns the list of available forward actions for the current state.
  /// Most states have exactly one action; REPOSITIONING has three.
  List<StateAction> get availableActions => actionsFor(_current);

  static List<StateAction> actionsFor(OrderState state) {
    switch (state) {
      case OrderState.waiting:
        return [
          const StateAction(
            label: 'Pedido Atribuído',
            nextState: OrderState.orderAssigned,
          ),
        ];
      case OrderState.orderAssigned:
        return [
          const StateAction(
            label: 'Chegada à Recolha',
            nextState: OrderState.arrivalPickup,
          ),
        ];
      case OrderState.arrivalPickup:
        return [
          const StateAction(
            label: 'Pedido Recolhido',
            nextState: OrderState.orderCollected,
          ),
        ];
      case OrderState.orderCollected:
        return [
          const StateAction(
            label: 'Chegada à Entrega',
            nextState: OrderState.arrivalDelivery,
          ),
        ];
      case OrderState.arrivalDelivery:
        return [
          const StateAction(
            label: 'Entrega Concluída',
            nextState: OrderState.deliveryComplete,
          ),
        ];
      case OrderState.deliveryComplete:
        return [
          const StateAction(
            label: 'Reposicionamento',
            nextState: OrderState.repositioning,
          ),
        ];
      case OrderState.repositioning:
        return [
          const StateAction(
            label: 'Chegada ao Ponto de Espera',
            nextState: OrderState.waiting,
            endsOrder: true,
          ),
          const StateAction(
            label: 'Novo Pedido Atribuído',
            nextState: OrderState.orderAssigned,
            endsOrder: true,
            startsNewOrder: true,
          ),
          const StateAction(
            label: 'Terminar Turno',
            endsOrder: true,
            endsShift: true,
          ),
        ];
    }
  }

  /// Applies a [StateAction] and returns the previous state (for undo).
  OrderState apply(StateAction action) {
    final previous = _current;
    if (action.nextState != null) {
      _current = action.nextState!;
    }
    return previous;
  }

  /// Reverts to a [previousState] (used by the 20-second undo window).
  void revert(OrderState previousState) {
    _current = previousState;
  }

  /// Resets to WAITING for a new shift.
  void reset() {
    _current = OrderState.waiting;
  }
}
