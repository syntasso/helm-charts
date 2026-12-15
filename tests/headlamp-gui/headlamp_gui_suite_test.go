package headlamp_gui_test

import (
	"testing"

	. "github.com/onsi/ginkgo/v2"
	. "github.com/onsi/gomega"
)

func TestHeadlampGui(t *testing.T) {
	RegisterFailHandler(Fail)
	RunSpecs(t, "HeadlampGui Suite")
}
