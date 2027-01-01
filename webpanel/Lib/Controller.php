<?php

namespace Lib;

use Config\Config;

abstract class Controller {
  protected $db_conn;
  public $name;
  # the action being run (e.g. 'log' for logAction), so before() can depend on it
  protected $action;

  public function __construct($name) {
    $this->name = $name;
    $this->connectToDB();
  }

  # mapping to provide a before and after functionality
  public function __call($name, $args) {
    $method = $name . 'Action';
    $path = explode('\\', get_called_class());

    if (method_exists($this, $method)) {
      $this->action = $name;
      if ($this->before() !== false) {
        call_user_func_array([$this, $method], $args);
        $this->after();
      }
    } else {
      View::notFound();
    }
  }

  # runs before controller execution
  protected function before() { }

  # runs after controller execution
  protected function after() { }

  # dynamically loads a model within the controller based
  # on the provided name
  protected function loadModel($name) {
    require '../App/Models/' . $name . '.php';
    $model_obj = '\App\Models\\' . $name;
    return new $model_obj($this->db_conn);
  }

  # establishes connection with database
  private function connectToDB() {
    $this->db_conn = new \SQLite3(Config::DB_FILE);
    # wait while a pass or another visitor writes, instead of "database is locked" on the page
    $this->db_conn->busyTimeout(5000);
  }
}

?>
